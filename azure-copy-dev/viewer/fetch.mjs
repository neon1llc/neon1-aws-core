// fetch.mjs - Downloads the log copies from Azure into ./logs and opens them on this machine.
// Usage: AGE_KEY=<private key> node fetch.mjs <storage-account>    (needs `az login`, and `npm ci` in ../job)
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { Decrypter } from '../job/node_modules/age-encryption/dist/index.js';

const account = process.argv[2];
if (!account || !process.env.AGE_KEY) throw new Error('usage: see the top of this file');
const az = (...args) => execFileSync('az', [...args, '--account-name', account, '--auth-mode', 'login', '-o', 'json'], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });

const out = new URL('./logs/', import.meta.url);
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
const names = JSON.parse(az('storage', 'blob', 'list', '--container-name', 'logs', '--num-results', '*')).map((b) => b.name).filter((n) => n.endsWith('.ndjson.gz.age'));
for (const [n, name] of names.entries()) {
  const file = new URL('blob.age', out).pathname;
  az('storage', 'blob', 'download', '--container-name', 'logs', '--name', name, '--file', file, '--overwrite');
  const decrypter = new Decrypter();
  decrypter.addIdentity(process.env.AGE_KEY);
  writeFileSync(new URL(`${n}.ndjson.gz`, out), await decrypter.decrypt(readFileSync(file)));
  rmSync(file);
}
console.log(`${names.length} log files`);
