// index.mjs - Copies 1NEON data (daily) or selected logs (weekly) to Azure Blob, sealed with a public key first.
// The event is { "kind": "data" } or { "kind": "logs" }.
import { gzipSync, gunzipSync } from 'node:zlib';
import { DynamoDBClient, DescribeTableCommand, ExportTableToPointInTimeCommand, DescribeExportCommand } from '@aws-sdk/client-dynamodb';
import { S3Client, ListObjectsV2Command, GetObjectCommand, GetObjectTaggingCommand, DeleteObjectCommand } from '@aws-sdk/client-s3';
import { CloudWatchLogsClient, paginateFilterLogEvents } from '@aws-sdk/client-cloudwatch-logs';
import { seal, scrub, sha256, blobName, bundler, skipReason } from './lib.mjs';
import { signIn, put } from './azure.mjs';

const env = process.env;
const ddb = new DynamoDBClient({});
const s3 = new S3Client({});
const logs = new CloudWatchLogsClient({});
// The largest single object held in memory; anything bigger stops the run so it is noticed
const LIMIT = 200 * 1024 * 1024;
// Files are packed into blobs of about this size: thousands of small writes would be slow, and Azure bills each one
const BUNDLE = 64 * 1024 * 1024;
// Files read from S3 at once, and the most bytes held for them
const AT_ONCE = 16;
const IN_FLIGHT = 256 * 1024 * 1024;

async function read(Bucket, Key) {
  const object = await s3.send(new GetObjectCommand({ Bucket, Key }));
  if (object.ContentLength > LIMIT) throw new Error(`Object over ${LIMIT} bytes in ${Bucket}`);
  const body = await object.Body.transformToByteArray();
  return { object, bytes: Buffer.from(body.buffer, body.byteOffset, body.byteLength) };
}

async function* keys(Bucket, Prefix) {
  let ContinuationToken;
  do {
    const page = await s3.send(new ListObjectsV2Command({ Bucket, Prefix, ContinuationToken }));
    yield* page.Contents ?? [];
    ContinuationToken = page.NextContinuationToken;
  } while (ContinuationToken);
}

async function exportTable(context) {
  const ExportTime = new Date();
  const { ExportDescription } = await ddb.send(new ExportTableToPointInTimeCommand({
    TableArn: env.TABLE_ARN, ExportTime, S3Bucket: env.STAGING_BUCKET, ExportFormat: 'DYNAMODB_JSON',
  }));
  const ExportArn = ExportDescription.ExportArn;
  for (;;) {
    const { ExportDescription: now } = await ddb.send(new DescribeExportCommand({ ExportArn }));
    if (now.ExportStatus === 'COMPLETED') return { time: ExportTime, items: now.ItemCount, arn: ExportArn };
    if (now.ExportStatus === 'FAILED') throw new Error(`Table export failed: ${now.FailureCode}`);
    if (context.getRemainingTimeInMillis() < 60_000) throw new Error('Table export did not finish in time');
    await new Promise((done) => setTimeout(done, 15_000));
  }
}

async function copyData(context, send, day) {
  const exported = await exportTable(context);
  const { Table } = await ddb.send(new DescribeTableCommand({ TableName: env.TABLE_ARN.split('/').pop() }));
  const files = [];
  const add = async (source, bytes, extra = {}) => {
    const blob = blobName(`data/${day}`, source);
    await send(blob, bytes);
    files.push({ source, blob, size: bytes.length, sha256: sha256(bytes), ...extra });
  };

  const prefix = `AWSDynamoDB/${exported.arn.split('/').pop()}/`;
  for await (const { Key } of keys(env.STAGING_BUCKET, prefix)) {
    await add(`table/${Key.slice(prefix.length)}`, (await read(env.STAGING_BUCKET, Key)).bytes);
    // The plain export isn't needed once it is sealed and sent
    await s3.send(new DeleteObjectCommand({ Bucket: env.STAGING_BUCKET, Key }));
  }

  // Listed after the export's point in time; a file deleted since is recorded as skipped
  const bundle = bundler(`data/${day}`, send, BUNDLE);
  // Files the app never lets anyone download (infected, unscanned) or that were deleted during the run
  const skipped = [];
  const fetchFile = async (bucket, key) => {
    let TagSet; // stays unset if reading the tags fails, which stops the run
    try {
      ({ TagSet } = await s3.send(new GetObjectTaggingCommand({ Bucket: bucket, Key: key })));
      return { key, TagSet, ...(await read(bucket, key)) };
    } catch (error) {
      const reason = skipReason(error, key, TagSet);
      if (!reason) throw error;
      skipped.push({ bucket, key, reason });
      return null;
    }
  };
  const pack = async (bucket, group) => {
    for (const found of await Promise.all(group.map((key) => fetchFile(bucket, key)))) {
      if (!found) continue;
      const { key, object, bytes, TagSet } = found;
      files.push({
        source: `s3/${bucket}/${key}`, ...(await bundle.add(bytes)), size: bytes.length, sha256: sha256(bytes),
        bucket, key, contentType: object.ContentType, versionId: object.VersionId, tags: TagSet,
      });
    }
  };
  for (const bucket of env.FILE_BUCKETS.split(',')) {
    let group = [];
    let size = 0;
    for await (const { Key, Size } of keys(bucket)) {
      if (group.length === AT_ONCE || (group.length && size + Size > IN_FLIGHT)) {
        await pack(bucket, group);
        group = [];
        size = 0;
      }
      group.push(Key);
      size += Size;
    }
    await pack(bucket, group);
  }
  await bundle.flush();

  return {
    table: {
      exportTime: exported.time.toISOString(),
      items: exported.items,
      keySchema: Table.KeySchema,
      attributes: Table.AttributeDefinitions,
      indexes: (Table.GlobalSecondaryIndexes ?? []).map(({ IndexName, KeySchema, Projection }) => ({ IndexName, KeySchema, Projection })),
    },
    files,
    skipped,
  };
}

async function copyLogs(send, day) {
  const files = [];
  // Production reads fourteen days for a run every six, so one failed run loses nothing
  const startTime = Date.now() - Number(env.LOG_WINDOW_DAYS) * 24 * 3600 * 1000;
  for (const logGroupName of env.LOG_GROUPS.split(',')) {
    const lines = [];
    for await (const page of paginateFilterLogEvents({ client: logs }, { logGroupName, startTime })) {
      for (const event of page.events ?? []) {
        lines.push(JSON.stringify({ '@timestamp': new Date(event.timestamp).toISOString(), group: logGroupName, message: scrub(event.message) }));
      }
    }
    if (!lines.length) continue;
    const bytes = gzipSync(lines.join('\n') + '\n');
    const blob = `logs/${day}/${logGroupName.replace(/[^A-Za-z0-9-]+/g, '_')}.ndjson.gz.age`;
    await send(blob, bytes);
    files.push({ source: logGroupName, blob, events: lines.length, size: bytes.length, sha256: sha256(bytes) });
  }
  return { files };
}

// Tells Healthchecks, outside AWS, that this copy landed; it emails when one is late. A failed ping never fails a copy
async function ping(url) {
  if (!url) return;
  try {
    const res = await fetch(url, { method: 'POST', signal: AbortSignal.timeout(10_000) });
    if (!res.ok) console.error(`Healthchecks ping refused: ${res.status}`);
  } catch (error) {
    console.error(`Healthchecks ping failed: ${error.name}`);
  }
}

export async function handler({ kind }, context) {
  if (kind !== 'data' && kind !== 'logs') throw new Error('kind must be data or logs');
  const token = await signIn({ tenant: env.AZURE_TENANT_ID, clientId: env.AZURE_CLIENT_ID });
  const started = new Date();
  const day = started.toISOString().replace(/[:.]/g, '-');
  const write = async (name, bytes) => put({
    token, account: env.AZURE_ACCOUNT, container: kind === 'data' ? 'data' : 'logs', name,
    body: await seal(bytes, env.AGE_RECIPIENT),
  });

  const result = kind === 'data' ? await copyData(context, write, day) : await copyLogs(write, day);
  // Written last: a copy without its manifest is incomplete
  await write(`${kind}/${day}/manifest.json.age`, Buffer.from(JSON.stringify({ kind, started, ...result })));

  const done = { kind, files: result.files.length, bytes: result.files.reduce((sum, file) => sum + file.size, 0), skipped: result.skipped?.length ?? 0 };
  console.log(JSON.stringify(done));
  await ping(kind === 'data' ? env.PING_DATA : env.PING_LOGS);
  return done;
}
