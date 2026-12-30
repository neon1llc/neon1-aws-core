// scripts/apply-stack.test.mjs - What a deploy from GitHub may change, and the approval production needs. Terraform and AWS are stand-ins.
// The same file in every neon1 repository with a stack: change all of them together.

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { approvalCode, beyondCode, byHand, deletes, planned, safeForLog } from './apply-stack.mjs';

const change = (type, actions, { before = null, after = {}, ...rest } = {}) => ({ address: `${type}.x`, type, change: { actions, before, after, ...rest } });
const plan = (...changes) => ({ resource_changes: changes });
const cloud = {
  aws_lambda_function: ['create', 'update'], aws_lambda_permission: ['create'], aws_iam_role_policy: ['create', 'update'], aws_apigatewayv2_route: ['create', 'update'],
};


// --- Reading a plan ---

test('code, routes, and permissions under a ceiling may go from GitHub', () => {
  assert.deepEqual(byHand(plan(
    change('aws_lambda_function', ['update']),
    change('aws_apigatewayv2_route', ['create'], { after: { authorization_type: 'JWT', authorizer_id: 'a' } }),
    change('aws_apigatewayv2_route', ['update'], { before: { authorization_type: 'NONE', target: 'a' }, after: { authorization_type: 'NONE', target: 'b' } }),
    change('aws_iam_role_policy', ['update']),
    change('aws_lambda_permission', ['create'], { after: { principal: 'events.amazonaws.com' }, after_unknown: { source_arn: true } }),
    change('aws_lambda_permission', ['create'], { after: { principal: 'apigateway.amazonaws.com', source_arn: 'arn:api' } }),
    change('aws_dynamodb_table', ['no-op']),
    change('aws_ssm_parameter', ['read']),
  ), cloud), []);
});

test('anything unlisted, deleted, or opened is left for a person', () => {
  const refused = [
    change('aws_dynamodb_table', ['update']),
    change('aws_s3_bucket_policy', ['create']),
    change('aws_cognito_user_pool_client', ['update']),
    change('aws_lambda_function', ['delete']),
    change('aws_lambda_function', ['delete', 'create']),
    change('aws_lambda_function', ['create', 'delete']),
    change('aws_iam_role', ['create'], { after: { permissions_boundary: 'arn:ceiling' } }),
    change('aws_lambda_permission', ['create'], { after: { principal: '*', source_arn: 'arn:x' } }),
    change('aws_lambda_permission', ['create'], { after: { principal: 'apigateway.amazonaws.com' } }),
    change('aws_lambda_function', ['update'], { before: { role: 'a' }, after: { role: 'b' } }),
    change('aws_apigatewayv2_route', ['create']),
    change('aws_apigatewayv2_route', ['create'], { after: { authorization_type: 'NONE' } }),
    change('aws_apigatewayv2_route', ['update'], { before: { authorization_type: 'JWT' }, after: { authorization_type: 'NONE' } }),
    change('aws_apigatewayv2_route', ['update'], { before: { authorization_type: 'JWT', authorizer_id: 'a' }, after: { authorization_type: 'JWT', authorizer_id: 'b' } }),
    change('aws_lambda_function', ['update'], { before: { tags: { Project: 'x' } }, after: { tags: {} } }),
    change('aws_lambda_function', ['update'], { before: { tags_all: { Budget: 'x' } }, after: { tags_all: {} } }),
    change('aws_lambda_function', ['update'], { before: { reserved_concurrent_executions: 1 }, after: { reserved_concurrent_executions: -1 } }),
    change('aws_lambda_function', ['no-op'], { importing: { id: 'other' } }),
    change('toString', ['update']),
  ];
  for (const item of refused) assert.equal(byHand(plan(item), cloud).length, 1, JSON.stringify(item));
});

test('a stack that GitHub may change as a whole still leaves deleting what holds data to a person', () => {
  const keep = ['aws_dynamodb_table'];
  assert.deepEqual(byHand(plan(change('aws_iam_role', ['create']), change('aws_lambda_function', ['delete']), change('aws_dynamodb_table', ['update'])), 'any', keep), []);
  assert.equal(byHand(plan(change('aws_dynamodb_table', ['delete', 'create'])), 'any', keep).length, 1);
});

test('dev never reserves capacity from the pool production shares', () => {
  const reserve = (actions, before, after) => plan(change('aws_lambda_function', actions, { before: before && { reserved_concurrent_executions: before }, after: { reserved_concurrent_executions: after } }));
  for (const one of [reserve(['create'], null, 1), reserve(['update'], -1, 5)]) {
    assert.equal(byHand(one, cloud, [], 'dev').length, 1);
    assert.deepEqual(byHand(one, cloud, [], 'prod'), []);
  }
  for (const one of [reserve(['create'], null, -1), reserve(['update'], 5, 5)]) assert.deepEqual(byHand(one, cloud, [], 'dev'), []);
});

test('a function\'s new code doesn\'t count as a change of settings', () => {
  const code = { before: { source_code_hash: 'a', memory_size: 1 }, after: { source_code_hash: 'b', memory_size: 1 }, after_unknown: { last_modified: true } };
  assert.equal(beyondCode(plan(change('aws_lambda_function', ['update'], code))), 0);
  assert.equal(beyondCode(plan(change('aws_lambda_function', ['update'], { ...code, after: { source_code_hash: 'b', memory_size: 2 } }), change('aws_sns_topic', ['create']))), 2);
});

test('a replacement counts as a deletion, whichever half comes first', () => {
  assert.deepEqual(deletes(plan(change('a', ['update']), change('b', ['delete']), change('c', ['create', 'delete']))), ['b.x', 'c.x']);
  assert.deepEqual(planned({}), []);
});

test('the code changes with the commit, a built file, or a planned value, and with nothing else', () => {
  const dir = mkdtempSync(join(tmpdir(), 'code-'));
  try {
    writeFileSync(join(dir, 'a.js'), 'one');
    const base = { commit: 'c1', built: [dir], plan: plan(change('b', ['update'], { after: { v: 1 } }), change('a', ['create'])) };
    const code = approvalCode(base);
    assert.match(code, /^[0-9a-f]{20}$/);
    assert.equal(approvalCode({ ...base, plan: plan(...base.plan.resource_changes.toReversed(), change('c', ['no-op'])) }), code);
    assert.notEqual(approvalCode({ ...base, commit: 'c2' }), code);
    assert.notEqual(approvalCode({ ...base, plan: plan(change('b', ['update'], { after: { v: 2 } }), change('a', ['create'])) }), code);
    writeFileSync(join(dir, 'a.js'), 'two');
    assert.notEqual(approvalCode(base), code);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});


test('what GitHub logs holds no private value, address, or account number', () => {
  const values = 'owner = "neon person"\nzone = "Z0123ABC"\nmany = ["other@example.com"]';
  const error = `Error: Invalid value

  on /tmp/x/private.tfvars line 1:
   1: owner = "neon person"

aws_sns.x["other@example.com"]: AccessDenied for arn:aws:iam::111122223333:role/a in Z0123ABC, someone.else@example.org, neon person`;
  const shown = safeForLog(error, values);
  assert.match(shown, /Error: Invalid value/);
  assert.match(shown, /AccessDenied for arn:aws:iam::\(account\):role\/a/);
  for (const hidden of ['neon person', 'example', '111122223333', 'Z0123ABC']) assert.ok(!shown.includes(hidden), `${hidden} is in: ${shown}`);
  const json = '{"zone_id": "Z0SECRET", "owner": {"phones": ["+15550100"]}, "live": true}';
  assert.equal(safeForLog('zone Z0SECRET, +15550100, live is true', json), 'zone (private), (private), live is true');
});


// --- Whole runs, in a small repository with stand-ins for terraform and aws ---

const kept = 'person@example.com';

function repository(planJson, { stored = true, config = {} } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'stack-'));
  const bin = join(root, 'bin');
  for (const dir of [bin, join(root, 'scripts'), join(root, 'infra/envs/dev'), join(root, 'infra/envs/prod'), join(root, 'out')]) mkdirSync(dir, { recursive: true });
  cpSync(new URL('./apply-stack.mjs', import.meta.url), join(root, 'scripts/apply-stack.mjs'));
  writeFileSync(join(root, 'out/index.mjs'), 'code');
  writeFileSync(join(root, 'plan.json'), JSON.stringify(planJson));
  writeFileSync(join(root, 'infra/deploy.json'), JSON.stringify({ stack: 'thing', privateFile: 'infra/envs/{env}/private.auto.tfvars', built: ['out'], cloud, ...config }));
  const script = (name, body) => { writeFileSync(join(bin, name), `#!/usr/bin/env bash\n${body}\n`); chmodSync(join(bin, name), 0o755); };
  script('terraform', `echo "$*" >> "${root}/calls"
echo "\${TF_PLUGIN_CACHE_DIR:-shared}" >> "${root}/caches"
case "$2" in
  init) if [ -f "${root}/init" ]; then cat "${root}/init" >> infra/envs/dev/.terraform.lock.hcl; fi ;;
  plan) if [ -f "${root}/broken" ]; then echo 'Error: bad ${kept}' >&2; exit 1; fi; for a in "$@"; do case "$a" in -var-file=*) cat "\${a#-var-file=}" > "${root}/values";; esac; done; echo "full plan with ${kept}" ;;
  show) cat "${root}/plan.json" ;;
  apply) echo 'aws_x.y: Modifications complete after 1s [id=${kept}]'; echo 'Apply complete! Resources: 0 added, 1 changed, 0 destroyed.' ;;
esac`);
  script('aws', stored ? `echo '${stored === true ? `owner = "${kept}"` : stored}'` : 'echo "An error occurred (ParameterNotFound)" >&2; exit 254');
  for (const args of [['init', '-q'], ['-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'core.hooksPath=/dev/null', 'commit', '-q', '--allow-empty', '-m', 'one']]) spawnSync('git', args, { cwd: root });
  const run = (args, env = {}) => {
    const { GITHUB_ACTIONS: _a, GITHUB_OUTPUT: _b, GITHUB_STEP_SUMMARY: _c, ...clean } = process.env;
    return spawnSync(process.execPath, ['scripts/apply-stack.mjs', ...args], { cwd: root, encoding: 'utf8', input: '', env: { ...clean, PATH: `${bin}:${process.env.PATH}`, ...env } });
  };
  const calls = () => (existsSync(join(root, 'calls')) ? readFileSync(join(root, 'calls'), 'utf8') : '');
  return { root, run, calls, applied: () => / apply /.test(calls()), done: () => rmSync(root, { recursive: true, force: true }) };
}

const github = { GITHUB_ACTIONS: 'true' };
const safe = plan(change('aws_lambda_function', ['update'], { after: { owner: kept } }));

test('dev from GitHub applies in one run, with the stored values, and prints nobody\'s address', () => {
  const repo = repository(safe);
  try {
    const { status, stdout, stderr } = repo.run(['dev'], github);
    assert.equal(status, 0, stderr);
    assert.ok(repo.applied());
    // Its own folder of providers, gone afterward
    const caches = [...new Set(readFileSync(join(repo.root, 'caches'), 'utf8').trim().split('\n'))];
    assert.equal(caches.length, 1);
    assert.match(caches[0], /apply-stack-.*providers$/);
    assert.ok(!existsSync(caches[0]));
    assert.match(readFileSync(join(repo.root, 'values'), 'utf8'), /owner/);
    assert.doesNotMatch(stdout + stderr, new RegExp(kept));
    writeFileSync(join(repo.root, 'broken'), '');
    const broken = repo.run(['dev'], github);
    assert.equal(broken.status, 1);
    assert.match(broken.stderr, /Error: bad/);
    assert.doesNotMatch(broken.stdout + broken.stderr, new RegExp(kept));
  } finally { repo.done(); }
});

test('production from GitHub applies only the plan whose code it was given', () => {
  const repo = repository(safe);
  try {
    assert.equal(repo.run(['prod'], github).status, 1);
    assert.equal(repo.run(['prod', '--yes'], github).status, 1);
    assert.equal(repo.calls(), '');
    const output = join(repo.root, 'output');
    const first = repo.run(['prod', '--plan-only'], { ...github, GITHUB_OUTPUT: output });
    assert.equal(first.status, 0, first.stderr);
    assert.doesNotMatch(first.stdout, new RegExp(kept));
    const code = readFileSync(output, 'utf8').match(/^code=([0-9a-f]{20})$/m)[1];
    assert.equal(repo.run(['prod', '--approve', '0'.repeat(20)], github).status, 1);
    assert.equal(repo.run(['prod', '--approve'], github).status, 1);
    assert.ok(!repo.applied());
    writeFileSync(join(repo.root, 'plan.json'), JSON.stringify(plan(change('aws_lambda_function', ['update'], { after: { owner: 'someone else' } }))));
    assert.match(repo.run(['prod', '--approve', code], github).stderr, /does not match/);
    assert.ok(!repo.applied());
    writeFileSync(join(repo.root, 'plan.json'), JSON.stringify(safe));
    assert.equal(repo.run(['prod', '--approve', code], github).status, 0);
    assert.ok(repo.applied());
    // Run again after it applied, it goes on to the rest of the release without applying a second time
    writeFileSync(join(repo.root, 'plan.json'), JSON.stringify(plan(change('aws_lambda_function', ['no-op']))));
    const applies = repo.calls().match(/ apply /g).length;
    assert.equal(repo.run(['prod', '--approve', code], github).status, 0);
    assert.equal(repo.calls().match(/ apply /g).length, applies);
    // Even then only with the files that were approved, and never with a made-up code
    assert.match(repo.run(['prod', '--approve', '0'.repeat(20)], github).stderr, /does not match/);
    writeFileSync(join(repo.root, 'out/index.mjs'), 'other code');
    assert.match(repo.run(['prod', '--approve', code], github).stderr, /does not match/);
  } finally { repo.done(); }
});

test('a plan with something for a person changes nothing from GitHub, and no option gets around it', () => {
  const repo = repository(plan(change('aws_lambda_function', ['update']), change('aws_dynamodb_table', ['delete', 'create'])));
  try {
    for (const args of [['dev'], ['dev', '--yes'], ['dev', '--allow-destroy'], ['dev', '-target=x'], ['prod', '--plan-only']]) assert.equal(repo.run(args, github).status, 1, args.join(' '));
    assert.ok(!repo.applied());
    // By hand it stops too, until the deletion is meant
    assert.match(repo.run(['dev', '--yes']).stderr, /deletes something/);
    assert.ok(!repo.applied());
    assert.equal(repo.run(['dev', '--yes', '--allow-destroy']).status, 0);
    assert.ok(repo.applied());
  } finally { repo.done(); }
});

test('setting up on GitHub may add this machine\'s checksum to the lock file, and no provider or version', () => {
  const repo = repository(safe);
  try {
    writeFileSync(join(repo.root, 'infra/envs/dev/.terraform.lock.hcl'), 'provider "aws" {\n  version = "6.0.0"\n    "h1:mac",\n    "zh:signed",\n');
    writeFileSync(join(repo.root, 'init'), '    "h1:linux",\n');
    assert.equal(repo.run(['dev'], github).status, 0);
    rmSync(join(repo.root, 'calls'));
    writeFileSync(join(repo.root, 'init'), 'provider "other" {\n  version = "1.0.0"\n');
    assert.match(repo.run(['dev'], github).stderr, /lock file/);
    assert.ok(!repo.applied());
  } finally { repo.done(); }
});

test('by hand, a release deletes what its removals.txt names and nothing else', () => {
  const [gone, other] = [change('aws_cloudwatch_metric_alarm', ['delete']), change('aws_dynamodb_table', ['delete'])];
  const repo = repository(plan(gone));
  try {
    writeFileSync(join(repo.root, 'infra/envs/prod/removals.txt'), `# About\n${gone.address}\n`);
    assert.equal(repo.run(['prod', '--yes']).status, 0);
    assert.ok(repo.applied());
    for (const more of [plan(gone, other), plan({ ...gone, change: { ...gone.change, actions: ['delete', 'create'] } })]) {
      writeFileSync(join(repo.root, 'plan.json'), JSON.stringify(more));
      assert.match(repo.run(['prod', '--yes']).stderr, /deletes something/);
    }
    // GitHub's role can delete nothing, named or not
    writeFileSync(join(repo.root, 'plan.json'), JSON.stringify(plan(gone)));
    assert.equal(repo.run(['prod', '--plan-only'], github).status, 1);
  } finally { repo.done(); }
});

test('the plan names what each update changes and the rights a role gains, never a value', () => {
  const policy = (...actions) => JSON.stringify({ Statement: actions.map(Action => ({ Effect: 'Allow', Action, Resource: '*' })) });
  const env = variables => [{ variables }];
  const repo = repository(plan(
    change('aws_lambda_function', ['update'], { before: { memory_size: 1, environment: env({ KEEP: 'a', OWNERS: 'old-secret' }) }, after: { memory_size: 2, environment: env({ KEEP: 'a', OWNERS: 'new-secret' }) } }),
    change('aws_iam_role_policy', ['update'], { before: { policy: policy('s3:GetObject') }, after: { policy: policy('s3:GetObject', 's3:DeleteObject') } }),
  ));
  try {
    const { stdout, status } = repo.run(['prod', '--plan-only'], github);
    assert.equal(status, 0);
    assert.match(stdout, /aws_lambda_function\.x \(memory_size, OWNERS\)/);
    assert.match(stdout, /new or changed rights: Allow s3:DeleteObject on \*, no limit\)/);
    assert.doesNotMatch(stdout, /-secret|GetObject/);
  } finally { repo.done(); }
});

test('a dropped limit, a "Not", and a lost refusal all show', () => {
  const rule = (...Statement) => ({ policy: JSON.stringify({ Statement }) });
  const limited = { Effect: 'Allow', Action: 'ses:SendEmail', Resource: '*', Condition: { StringEquals: { 'ses:FromAddress': 'x' } } };
  const { Condition: _, ...open } = limited;
  const repo = repository(plan(change('aws_iam_role_policy', ['update'], {
    before: rule(limited, { Effect: 'Deny', Action: 's3:PutObject', Resource: 'a' }),
    after: rule(open, { Effect: 'Allow', NotAction: 'iam:*', NotResource: 'b', Condition: limited.Condition }),
  })));
  try {
    const { stdout } = repo.run(['prod', '--plan-only'], github);
    assert.match(stdout, /Allow ses:SendEmail on \*, no limit/);
    assert.match(stdout, /Allow all but iam:\* on all but b, limited by ses:FromAddress/);
    assert.match(stdout, /no longer refused: Deny s3:PutObject on a/);
  } finally { repo.done(); }
});

test('private values that aren\'t valid JSON stop the deploy unquoted', () => {
  const repo = repository(safe, { stored: '{"alert_email": hidden-value}' });
  try {
    const { status, stdout, stderr } = repo.run(['dev'], github);
    assert.equal(status, 1);
    assert.match(stderr, /aren't valid JSON/);
    assert.doesNotMatch(stdout + stderr, /hidden|alert/);
  } finally { repo.done(); }
});

test('a plan with parts this can\'t read is refused', () => {
  for (const extra of [{ action_invocations: [{}] }, { deferred_changes: [{}] }, { complete: false }]) {
    const repo = repository({ ...safe, ...extra });
    try { assert.equal(repo.run(['dev'], github).status, 1); assert.ok(!repo.applied()); } finally { repo.done(); }
  }
});

test('missing private values stop a deploy; by hand, the file on this Mac stands in', () => {
  const repo = repository(safe, { stored: false });
  try {
    assert.equal(repo.run(['dev'], github).status, 1);
    assert.equal(repo.run(['dev', '--yes']).status, 1);
    writeFileSync(join(repo.root, 'infra/envs/dev/private.auto.tfvars'), 'owner = "here"');
    assert.equal(repo.run(['dev'], github).status, 1);
    assert.ok(!repo.applied());
    assert.equal(repo.run(['dev', '--yes']).status, 0);
    assert.equal(readFileSync(join(repo.root, 'values'), 'utf8'), 'owner = "here"');
  } finally { repo.done(); }
});

test('several folders are planned before any is applied, and an environment can have its own rules', () => {
  const repo = repository(plan(change('aws_iam_role_policy', ['update'], { before: { policy: '{}' }, after: { policy: '{"Statement":[{"Effect":"Allow","Action":"s3:*","Resource":"*"}]}' } }), change('aws_sns_topic', ['delete'])), {
    config: { names: true, prod: { cloud: 'any', keep: ['aws_dynamodb_table'], folders: ['infra/envs/dev', 'infra/envs/prod'] }, dev: { cloud: null } },
  });
  try {
    const output = join(repo.root, 'output');
    const first = repo.run(['prod', '--plan-only'], { ...github, GITHUB_OUTPUT: output });
    assert.equal(first.status, 0, first.stderr);
    assert.match(first.stdout, /update infra\/envs\/dev: aws_iam_role_policy\.x \(policy\)/);
    assert.match(readFileSync(output, 'utf8'), /^changes=4$/m);
    const code = readFileSync(output, 'utf8').match(/^code=(.+)$/m)[1];
    assert.equal(repo.run(['prod', '--approve', code], github).status, 0);
    const order = repo.calls().split('\n').filter(line => / (plan|apply) /.test(line)).map(line => line.split(' ').slice(0, 2).join(' '));
    assert.deepEqual(order.slice(-4), ['-chdir=infra/envs/dev plan', '-chdir=infra/envs/prod plan', '-chdir=infra/envs/dev apply', '-chdir=infra/envs/prod apply']);
    assert.match(repo.run(['dev'], github).stderr, /isn't deployed from GitHub yet/);
  } finally { repo.done(); }
});
