// restore.mjs - Brings one data copy back from Azure.
// Check:   AWS_PROFILE=neon1 AGE_KEY_FILE=<file> [ENVIRONMENT=prod] node restore.mjs <storage-account> <staging-bucket>
//          Production's key is only in Bitwarden: read -rs AGE_KEY && export AGE_KEY, then paste, instead of a file.
//          Loads a new table <source>-azure-restore, compares it and the files with the originals, and deletes it.
// Restore: the same, with TABLE=<new table name> and BUCKETS=<copied bucket>=<bucket to fill>[,...]
//          Writes the table and files and keeps them. Never reads the originals, so it works when they are gone.
// Either:  COPY=<part of a copy's date, such as 2027-01-04> picks an older copy than the latest.
// Needs `az login`.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { gunzipSync } from 'node:zlib';
import { isDeepStrictEqual } from 'node:util';
import { Decrypter } from './job/node_modules/age-encryption/dist/index.js';
import { DynamoDBClient, ImportTableCommand, DescribeImportCommand, DeleteTableCommand, paginateScan } from './job/node_modules/@aws-sdk/client-dynamodb/dist-cjs/index.js';
import { S3Client, PutObjectCommand, GetObjectCommand } from './job/node_modules/@aws-sdk/client-s3/dist-cjs/index.js';
import { sha256 } from './job/lib.mjs';

const [account, staging] = process.argv.slice(2);
if (!account || !staging || !(process.env.AGE_KEY || process.env.AGE_KEY_FILE)) throw new Error('usage: see the top of this file');
const SOURCE = `1neon-${process.env.ENVIRONMENT ?? 'dev'}`;
const KEEP = Boolean(process.env.TABLE);
const TARGET = process.env.TABLE ?? `${SOURCE}-azure-restore`;
const INTO = new Map((process.env.BUCKETS ?? '').split(',').filter(Boolean).map((pair) => pair.split('=')));
if (KEEP && !INTO.size) throw new Error('a restore needs BUCKETS as well as TABLE');
const ddb = new DynamoDBClient({ region: 'us-east-1' });
const s3 = new S3Client({ region: 'us-east-1' });
const work = mkdtempSync(join(tmpdir(), 'azure-restore-'));
const az = (...args) => execFileSync('az', [...args, '--account-name', account, '--auth-mode', 'login', '-o', 'json'], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });

const identity = (process.env.AGE_KEY ?? readFileSync(process.env.AGE_KEY_FILE, 'utf8')).split('\n').find((line) => line.startsWith('AGE-SECRET-KEY-'));
async function open(blob) {
  const file = join(work, 'blob');
  az('storage', 'blob', 'download', '--container-name', 'data', '--name', blob, '--file', file, '--overwrite');
  const decrypter = new Decrypter();
  decrypter.addIdentity(identity);
  return Buffer.from(await decrypter.decrypt(readFileSync(file)));
}

async function rows(TableName, keyNames) {
  const found = new Map();
  for await (const page of paginateScan({ client: ddb }, { TableName, ConsistentRead: true })) {
    for (const item of page.Items ?? []) found.set(JSON.stringify(keyNames.map((name) => item[name])), item);
  }
  return found;
}

let created = false;
try {
  const started = Date.now();
  const names = JSON.parse(az('storage', 'blob', 'list', '--container-name', 'data', '--num-results', '*')).map((b) => b.name);
  const latest = names.filter((n) => n.endsWith('/manifest.json.age') && n.includes(process.env.COPY ?? '')).sort().at(-1);
  if (!latest) throw new Error('no complete copy in Azure');
  const manifest = JSON.parse(await open(latest));
  console.log(`copy ${latest}: ${manifest.files.length} files, ${manifest.skipped?.length ?? 0} left out, table at ${manifest.table.exportTime}`);
  if (manifest.skipped?.length) console.log(JSON.stringify(manifest.skipped, null, 2));
  if (KEEP) {
    const unmapped = [...new Set(manifest.files.filter((f) => f.bucket && !INTO.has(f.bucket)).map((f) => f.bucket))];
    if (unmapped.length) throw new Error(`BUCKETS lacks ${unmapped.join(', ')}`);
  }

  let filesSame = 0;
  let filesWritten = 0;
  let gone = 0;
  const bad = [];
  const tableData = [];
  // Files sit end to end in bundles, in manifest order, so each bundle is fetched once
  let held = {};
  const originals = [];
  for (const file of manifest.files) {
    if (held.name !== file.blob) held = { name: file.blob, bytes: await open(file.blob) };
    const bytes = file.offset === undefined ? held.bytes : held.bytes.subarray(file.offset, file.offset + file.size);
    if (sha256(bytes) !== file.sha256) { bad.push(`checksum: ${file.source}`); continue; }
    if (file.bucket && KEEP) {
      await s3.send(new PutObjectCommand({
        Bucket: INTO.get(file.bucket), Key: file.key, Body: bytes, ContentType: file.contentType,
        Tagging: file.tags?.length ? file.tags.map((t) => `${encodeURIComponent(t.Key)}=${encodeURIComponent(t.Value)}`).join('&') : undefined,
      }));
      filesWritten += 1;
    } else if (file.bucket) originals.push(file);
    else if (/\/data\/.+\.json\.gz$/.test(file.source)) tableData.push(bytes);
  }
  for (let n = 0; n < originals.length; n += 16) {
    await Promise.all(originals.slice(n, n + 16).map(async (file) => {
      let original;
      try {
        original = await s3.send(new GetObjectCommand({ Bucket: file.bucket, Key: file.key, VersionId: file.versionId }));
      } catch (error) {
        if (error.name !== 'NoSuchKey' && error.name !== 'NoSuchVersion') throw error;
        gone += 1;
        return;
      }
      if (sha256(Buffer.from(await original.Body.transformToByteArray())) === file.sha256) filesSame += 1;
      else bad.push(`differs from source: ${file.blob}`);
    }));
  }

  const prefix = `restore/${started}/`;
  for (const [n, bytes] of tableData.entries()) {
    gunzipSync(bytes);
    await s3.send(new PutObjectCommand({ Bucket: staging, Key: `${prefix}${n}.json.gz`, Body: bytes }));
  }
  const { keySchema, attributes, indexes } = manifest.table;
  const { ImportTableDescription } = await ddb.send(new ImportTableCommand({
    S3BucketSource: { S3Bucket: staging, S3KeyPrefix: prefix },
    InputFormat: 'DYNAMODB_JSON',
    InputCompressionType: 'GZIP',
    TableCreationParameters: {
      TableName: TARGET, BillingMode: 'PAY_PER_REQUEST', KeySchema: keySchema, AttributeDefinitions: attributes,
      ...(indexes.length && { GlobalSecondaryIndexes: indexes }),
    },
  }));
  created = true;
  let imported;
  for (;;) {
    const { ImportTableDescription: now } = await ddb.send(new DescribeImportCommand({ ImportArn: ImportTableDescription.ImportArn }));
    imported = now;
    if (now.ImportStatus === 'COMPLETED') break;
    if (now.ImportStatus !== 'IN_PROGRESS') throw new Error(`import ${now.ImportStatus}: ${now.FailureMessage}`);
    await new Promise((done) => setTimeout(done, 15_000));
  }

  if (KEEP) {
    console.log(JSON.stringify({ seconds: Math.round((Date.now() - started) / 1000), table: TARGET, rows: { exported: manifest.table.items, imported: imported.ImportedItemCount, errors: imported.ErrorCount }, files: filesWritten, bad }, null, 2));
    if (bad.length || imported.ErrorCount || imported.ImportedItemCount !== manifest.table.items) process.exitCode = 1;
  } else {
    const keyNames = keySchema.map((key) => key.AttributeName);
    const [live, restored] = [await rows(SOURCE, keyNames), await rows(TARGET, keyNames)];
    const missing = [...live.keys()].filter((k) => !restored.has(k)).length;
    const changed = [...restored].filter(([k, item]) => live.has(k) && !isDeepStrictEqual(item, live.get(k))).length;
    const extra = [...restored.keys()].filter((k) => !live.has(k)).length;
    console.log(JSON.stringify({
      seconds: Math.round((Date.now() - started) / 1000),
      files: { same: filesSame, gone, bad },
      rows: { exported: manifest.table.items, restored: restored.size, live: live.size, missing, changed, extra },
    }, null, 2));
    // Rows written or expired since the export show as differences, so read them before calling it failed
    if (bad.length || restored.size !== manifest.table.items) process.exitCode = 1;
  }
} finally {
  rmSync(work, { recursive: true, force: true });
  if (created && !KEEP) await ddb.send(new DeleteTableCommand({ TableName: TARGET })).catch((e) => console.error(`delete ${TARGET} by hand: ${e.name}`));
}
