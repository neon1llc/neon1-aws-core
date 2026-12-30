#!/usr/bin/env node

// scripts/apply-stack.mjs - Plans one environment's stack, reads the plan, and applies it. The one path for GitHub and the Mac.
//
// In GitHub Actions it stops before any change when the plan holds something the deploy role may not do (infra/deploy.json
// lists what it may), and production needs two runs: --plan-only prints a code, and --approve takes it. The code covers the
// commit, the built files, and every planned change, so the second run applies what the first one showed or nothing. By hand it
// lists the same things and asks, and a deletion needs its name in removals.txt or --allow-destroy.
//
// Usage: node scripts/apply-stack.mjs <dev|prod> [--plan-only | --approve <code>] [--yes] [--allow-destroy] [-target=... and other terraform plan options]
// infra/deploy.json (deploy.json where there's no infra folder) may set anything per environment ("prod": {...}):
//   cloud    the kinds of resource GitHub may change and how, or "any", which leaves only deletions of the kinds in "keep" to a person
//   names    true prints what changes by name alone, for a public log
//   folders  the Terraform folders, planned together and applied in order (infra/envs/<env> when it isn't set)
// The same file in every neon1 repository with a stack: change all of them together.

import { execFileSync, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { createInterface } from 'node:readline/promises';
import { fileURLToPath } from 'node:url';


// --- Reading a plan ---

const CALLERS = ['apigateway.amazonaws.com', 'events.amazonaws.com'];

/** What the plan changes, in a fixed order: reads and moves without a change are left out */
export const planned = plan => (plan.resource_changes ?? [])
  .filter(({ change }) => change.importing || change.actions.some(action => action !== 'no-op' && action !== 'read'))
  .sort((a, b) => (a.address < b.address ? -1 : 1));

/** What the plan deletes or replaces, less the deletions a release has named. A replacement is never one of those */
export const deletes = (plan, named = []) => planned(plan).filter(({ address, change }) => change.actions.includes('delete') && !(change.actions.length === 1 && named.includes(address))).map(({ address }) => address);

/** What an update takes away that the role can't: AWS has a separate call for each, and the role holds none of them */
const removes = (before, after) => ['tags', 'tags_all'].some(set => Object.keys(before?.[set] ?? {}).some(tag => after?.[set] && !(tag in after[set])))
  || (before?.reserved_concurrent_executions >= 0 && !(after?.reserved_concurrent_executions >= 0))
  || (before?.retention_in_days > 0 && !after?.retention_in_days);

/** Why this change waits for a person, or nothing when a deploy from GitHub may make it. A kind that isn't listed waits */
function refusal({ type, change }, cloud, keep, env) {
  const { actions, before, after, after_unknown: unknown } = change;
  const differs = (...names) => names.some(name => JSON.stringify(before?.[name] ?? null) !== JSON.stringify(after?.[name] ?? null));
  const update = actions[0] === 'update';
  if (cloud === 'any') return actions.includes('delete') && keep.includes(type) ? 'deletes or replaces it' : undefined;
  if (actions.includes('delete')) return 'deletes or replaces it';
  if (change.importing) return 'takes over something made elsewhere';
  if (!Object.hasOwn(cloud, type) || !actions.every(action => cloud[type].includes(action))) return 'is changed by hand';
  if (type === 'aws_lambda_permission' && !(CALLERS.includes(after?.principal) && (after.source_arn || unknown?.source_arn))) return 'lets a new kind of caller in';
  if (type === 'aws_lambda_function' && update && differs('role')) return 'gives the function another role';
  // Reserved from the one pool production also draws on, so dev's role can't. Found here, before AWS refuses it halfway through
  if (type === 'aws_lambda_function' && env === 'dev' && (update ? differs('reserved_concurrent_executions') : after?.reserved_concurrent_executions >= 0)) return 'reserves capacity';
  if (type === 'aws_apigatewayv2_route' && (update ? differs('authorization_type', 'authorizer_id', 'authorization_scopes') : (after?.authorization_type ?? 'NONE') === 'NONE')) return 'changes who a route lets in';
  if (update && removes(before, after)) return 'takes away a tag or a limit';
}

/** The settings an update changes, by name; a variable by its own name */
function settings({ before, after, after_unknown: unknown }) {
  const changed = (one, two) => [...new Set([...Object.keys(one ?? {}), ...Object.keys(two ?? {})])].filter(name => JSON.stringify(one?.[name]) !== JSON.stringify(two?.[name]));
  return [...new Set([...changed(before, after), ...Object.keys(unknown ?? {}).filter(name => unknown[name] === true)])]
    .flatMap(name => (name === 'environment' ? changed(before?.environment?.[0]?.variables, after?.environment?.[0]?.variables) : [name]));
}

/** How many changes are more than a function's new code, which every release brings */
const CODE = ['source_code_hash', 'code_sha256', 'last_modified', 'filename', 'version', 'qualified_arn', 'qualified_invoke_arn'];
export const beyondCode = plan => planned(plan).filter(({ type, change }) => !(type === 'aws_lambda_function' && change.actions[0] === 'update' && settings(change).every(name => CODE.includes(name)))).length;

/** What to read before approving: the settings an update changes, by name, and the rights a role's policy gains */
function detail({ type, change }, namesOnly) {
  const { actions, before, after, after_unknown: unknown } = change;
  if (!namesOnly && type === 'aws_iam_role_policy' && !actions.includes('delete')) {
    if (unknown?.policy) return ' (its rights are known only while applying)';
    const rights = policy => [JSON.parse(policy || '{}').Statement ?? []].flat().map(({ Sid, ...right }) => JSON.stringify(right));
    const [had, has] = [rights(before?.policy), rights(after?.policy)];
    const list = value => [value].flat().join(', ');
    // A limit, a "Not", or a lost refusal widens a right as much as a new action does, so each shows
    const say = right => {
      const { Effect, Action, NotAction, Resource, NotResource, Condition } = JSON.parse(right);
      const limits = Object.values(Condition ?? {}).flatMap(Object.keys);
      return `${Effect} ${NotAction ? `all but ${list(NotAction)}` : list(Action)} on ${NotResource ? `all but ${list(NotResource)}` : list(Resource)}, ${limits.length ? `limited by ${limits.join(', ')}` : 'no limit'}`;
    };
    const gained = has.filter(right => !had.includes(right)).map(say);
    const lost = had.filter(right => !has.includes(right) && JSON.parse(right).Effect === 'Deny').map(say);
    return [gained.length && ` (new or changed rights: ${gained.join('; ')})`, lost.length && ` (no longer refused: ${lost.join('; ')})`].filter(Boolean).join('');
  }
  if (actions[0] !== 'update') return '';
  const names = settings(change);
  return names.length ? ` (${names.join(', ')})` : '';
}

export const byHand = (plan, cloud, keep = [], env) => planned(plan).flatMap(item => {
  const why = refusal(item, cloud, keep, env);
  return why ? [`${item.address} ${why}`] : [];
});


// --- The approval code ---

/** Every file under a path, sorted, so the same build gives the same list on any machine */
const files = path => (statSync(path).isDirectory()
  ? readdirSync(path).sort().flatMap(name => files(join(path, name)))
  : [path]);

/** One code for a commit, its built files, and every planned change with its values. A hash, so the values stay out of the log */
export function approvalCode({ commit, built, plan }) {
  const shipped = createHash('sha256').update(`${commit}\n`);
  for (const path of built.flatMap(files)) shipped.update(`${path} ${createHash('sha256').update(readFileSync(path)).digest('hex')}\n`);
  const changes = createHash('sha256').update(JSON.stringify(planned(plan).map(({ address, change }) => [address, change.actions, change.before, change.after, change.after_unknown])));
  // Ten characters for the commit and its files, then ten for the plan
  return shipped.digest('hex').slice(0, 10) + changes.digest('hex').slice(0, 10);
}


// --- Private values ---

const quiet = (command, args) => execFileSync(command, args, { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe'] });
const stop = message => { console.error(`apply-stack: ${message}`); process.exit(1); };

/** The stack's private values from Parameter Store, or, by hand and before they're stored there, from the file on this Mac */
function privateValues({ stack, privateFile }, env, cloudRun, dir) {
  const name = `/neon1/deploy/${stack}-${env}`;
  const read = spawnSync('aws', ['ssm', 'get-parameter', '--region', 'us-east-1', '--name', name, '--with-decryption', '--query', 'Parameter.Value', '--output', 'text'], { encoding: 'utf8' });
  let text = read.status === 0 ? read.stdout : undefined;
  if (text === undefined) {
    if (cloudRun || !/ParameterNotFound/.test(read.stderr ?? '')) stop(`can't read ${name}: ${safeForLog(read.stderr || String(read.error)).trim()}`);
    const path = privateFile.replaceAll('{env}', env).replace('$PRIVATE_DIR', process.env.PRIVATE_DIR ?? 'PRIVATE_DIR-is-not-set');
    const main = dirname(quiet('git', ['rev-parse', '--path-format=absolute', '--git-common-dir']).trim());
    const found = [path, resolve(main, path)].find(existsSync);
    if (!found) stop(`${name} isn't stored, and ${path} isn't here`);
    text = readFileSync(found, 'utf8');
  }
  // Read here first, because an error from a later reader would quote the text
  if (text.trimStart().startsWith('{')) {
    try { JSON.parse(text); } catch { stop(`the private values for ${stack} ${env} aren't valid JSON`); }
  }
  const file = join(dir, text.trimStart().startsWith('{') ? 'private.tfvars.json' : 'private.tfvars');
  writeFileSync(file, text, { mode: 0o600 });
  return { option: `-var-file=${file}`, text };
}

/** What GitHub's log may show: no private value, address, or account number, and none of the lines Terraform quotes from a file it can't read */
export function safeForLog(shown, values = '') {
  const texts = item => (typeof item === 'object' && item ? Object.values(item).flatMap(texts) : [String(item)]);
  const all = values.trimStart().startsWith('{') ? texts(JSON.parse(values)) : [...values.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map(([, value]) => value);
  const kept = all.filter(value => value.length > 3 && value !== 'true' && value !== 'false').sort((a, b) => b.length - a.length);
  const lines = shown.split('\n').filter(line => !/^[\s│]*\d+: /.test(line)).join('\n');
  return kept.reduce((text, value) => text.replaceAll(value, '(private)'), lines).replace(/[^\s"'<>[\]]+@[\w-]+\.[\w.-]+/g, '(private)').replace(/\b\d{12}\b/g, '(account)');
}


// --- The run ---

async function main() {
  // Terraform's own word for it works too
  const [env, ...rest] = process.argv.slice(2).map(option => (option === '-auto-approve' ? '--yes' : option));
  const flag = name => rest.includes(name);
  const approve = flag('--approve') ? rest[rest.indexOf('--approve') + 1] : undefined;
  const options = rest.filter(option => /^-[a-z]/.test(option));
  const known = ['--plan-only', '--approve', '--yes', '--allow-destroy', ...options];
  if (!['dev', 'prod'].includes(env) || rest.some(option => !known.includes(option) && option !== approve) || (flag('--approve') && !/^[0-9a-f]{20}$/.test(approve ?? ''))) {
    stop('usage: node scripts/apply-stack.mjs <dev|prod> [--plan-only | --approve <code>] [--yes] [--allow-destroy] [terraform plan options]');
  }
  const cloudRun = process.env.GITHUB_ACTIONS === 'true';
  if (cloudRun && (flag('--allow-destroy') || options.length)) stop('that option is only for a deploy by hand');
  if (cloudRun && env === 'prod' && !flag('--plan-only') && !approve) stop('production needs --plan-only first, then --approve with its code');

  process.chdir(join(dirname(fileURLToPath(import.meta.url)), '..'));
  const written = JSON.parse(readFileSync(['infra/deploy.json', 'deploy.json'].find(existsSync), 'utf8'));
  const config = { ...written, ...written[env] };
  const folders = config.folders ?? [`infra/envs/${env}`];
  if (cloudRun && !config.cloud) stop(`${config.stack} ${env} isn't deployed from GitHub yet`);
  // Without resource IDs, which can hold addresses
  const finished = shown => {
    const done = shown.split('\n').filter(line => /complete after|Apply complete/.test(line)).map(line => line.replace(/ \[id=.*\]$/, '')).join('\n');
    console.log(cloudRun ? safeForLog(done, values.text) : done);
  };
  const terraform = (folder, ...args) => {
    const run = spawnSync('terraform', [`-chdir=${folder}`, ...args], { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024, stdio: ['ignore', 'pipe', cloudRun ? 'pipe' : 'inherit'], env: { ...process.env, ...ownCache } });
    // An apply that stops halfway still says what it changed
    if (run.status !== 0 && args[0] === 'apply') finished(run.stdout ?? '');
    if (run.status !== 0) stop(`terraform ${args[0]} failed${cloudRun ? `\n${safeForLog(run.stderr ?? '', values.text)}` : ''}`);
    return run.stdout;
  };

  // A saved plan holds every value, secrets too, so it lives in a private folder and goes when this ends
  const work = mkdtempSync(join(tmpdir(), 'apply-stack-'));
  process.on('exit', () => rmSync(work, { recursive: true, force: true }));
  // The Mac's jobs share one folder of providers, and another job can be writing to it halfway through this one. A deploy keeps its own
  const ownCache = cloudRun ? { TF_PLUGIN_CACHE_DIR: join(work, 'providers') } : {};
  if (cloudRun) mkdirSync(ownCache.TF_PLUGIN_CACHE_DIR);
  const values = config.privateFile
    ? privateValues(config, env, cloudRun, work)
    : { option: `-var=expected_account_id=${quiet('aws', ['sts', 'get-caller-identity', '--query', 'Account', '--output', 'text']).trim()}` };

  const backend = Object.entries(config.backend ?? {}).map(([key, value]) => `-backend-config=${key}=${value.replaceAll('{env}', env)}`);
  const saved = folder => join(work, `${folder.replaceAll('/', '-')}.plan`);
  const plans = folders.map(folder => {
    // The lock file names each provider's version and its signed checksums. Setting up may add this machine's own checksum, and nothing else
    const locked = () => (existsSync(join(folder, '.terraform.lock.hcl')) ? readFileSync(join(folder, '.terraform.lock.hcl'), 'utf8').split('\n').filter(line => /^provider |^ *version |"zh:/.test(line)).join('\n') : '');
    const before = locked();
    terraform(folder, 'init', '-input=false', '-no-color', '-reconfigure', ...backend);
    if (cloudRun && locked() !== before) stop("the lock file doesn't name every provider at its version. Run terraform init on the Mac and commit it. Nothing was changed");
    const shown = terraform(folder, 'plan', '-input=false', '-no-color', `-out=${saved(folder)}`, values.option, ...options);
    // The full plan shows people's addresses, so only a deploy by hand prints it
    if (!cloudRun) console.log(shown);
    const plan = JSON.parse(terraform(folder, 'show', '-json', saved(folder)));
    if (plan.action_invocations?.length || plan.deferred_changes?.length || (cloudRun && plan.complete === false)) stop('the plan holds actions or put-off changes, which this can\'t read. Nothing was changed');
    return plan;
  });
  // Two folders can use one address, so each says its folder
  const plan = { resource_changes: plans.flatMap((one, index) => (one.resource_changes ?? []).map(item => (folders.length > 1 ? { ...item, address: `${folders[index]}: ${item.address}` } : item))) };

  const list = planned(plan).map(item => `  ${item.change.actions.join(' and ')} ${item.address}${detail(item, config.names)}`).map(line => (cloudRun ? safeForLog(line, values.text) : line));
  console.log(list.length ? `${config.stack} ${env}, ${list.length} planned:\n${list.join('\n')}` : `${config.stack} ${env}: the stack is as written`);

  const manual = byHand(plan, config.cloud ?? {}, config.keep, env);
  if (manual.length) console.log(`Not for a deploy from GitHub:\n${manual.map(line => `  ${cloudRun ? safeForLog(line, values.text) : line}`).join('\n')}`);
  if (manual.length && cloudRun) stop('nothing was changed. Apply this one by hand on the Mac');
  // infra/envs/<env>/removals.txt names what the next release may delete, one address to a line, as the plan prints it
  const removals = folders.map(folder => join(folder, 'removals.txt')).filter(existsSync).flatMap(path => readFileSync(path, 'utf8').split('\n').filter(line => line && !line.startsWith('#')));
  if (deletes(plan, removals).length && !(cloudRun && config.cloud === 'any') && !flag('--allow-destroy') && !flag('--plan-only')) stop('the plan deletes something. A settings file missing a line reads as "take that away". Name it in removals.txt, or pass --allow-destroy, if it is meant');

  const missing = config.built.filter(path => (cloudRun || flag('--plan-only') || approve) && !existsSync(path));
  if (missing.length) stop(`build first: ${missing.join(' and ')} isn't here`);
  const code = approvalCode({ commit: quiet('git', ['rev-parse', 'HEAD']).trim(), built: config.built.filter(existsSync), plan });
  if (flag('--plan-only')) {
    console.log(`Plan only: nothing changed. Code ${code}`);
    if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, `code=${code}\nchanges=${beyondCode(plan)}\n`);
    if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `### ${config.stack} ${env}\n\n\`\`\`\n${list.join('\n') || 'The stack is as written; only files change.'}\n\`\`\`\n`);
    return;
  }
  // A deploy that failed after its apply can run again: nothing is left to apply, but the commit and files must still be the approved ones
  if (approve && cloudRun && !list.length && approve.slice(0, 10) === code.slice(0, 10)) { console.log('Nothing left to apply'); return; }
  if (approve && approve !== code) stop('the code does not match: the commit, the build, or what AWS has now differs from the approved plan. Nothing was changed; start again with a new plan');
  if (!cloudRun && !flag('--yes') && !approve && list.length) {
    const ask = createInterface({ input: process.stdin, output: process.stdout });
    const answer = await ask.question(`Apply this to ${env}? Type yes: `);
    ask.close();
    if (answer !== 'yes') stop('nothing was changed');
  }
  for (const folder of folders) finished(terraform(folder, 'apply', '-input=false', '-no-color', saved(folder)));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) await main();
