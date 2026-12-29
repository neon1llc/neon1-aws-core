// index.mjs - Copies 1NEON data (daily) or selected logs (weekly) to Azure Blob, sealed with a public key first.
// The event is { "kind": "data" } or { "kind": "logs" }.
import { gzipSync, gunzipSync } from 'node:zlib';
import { DynamoDBClient, DescribeTableCommand, ExportTableToPointInTimeCommand, DescribeExportCommand } from '@aws-sdk/client-dynamodb';
import { S3Client, ListObjectsV2Command, GetObjectCommand, GetObjectTaggingCommand } from '@aws-sdk/client-s3';
import { CloudWatchLogsClient, paginateFilterLogEvents } from '@aws-sdk/client-cloudwatch-logs';
import { CloudWatchClient, PutMetricDataCommand } from '@aws-sdk/client-cloudwatch';
import { seal, scrub, sha256, blobName, bundler } from './lib.mjs';
import { signIn, put } from './azure.mjs';

const env = process.env;
const ddb = new DynamoDBClient({});
const s3 = new S3Client({});
const logs = new CloudWatchLogsClient({});
// The largest single object held in memory; anything bigger stops the run so it is noticed
const LIMIT = 200 * 1024 * 1024;
// Files are packed into blobs of about this size: thousands of small writes would be slow, and Azure bills each one
const BUNDLE = 64 * 1024 * 1024;
// Files read from S3 at once
const AT_ONCE = 16;

async function read(Bucket, Key) {
  const object = await s3.send(new GetObjectCommand({ Bucket, Key }));
  if (object.ContentLength > LIMIT) throw new Error(`Object over ${LIMIT} bytes in ${Bucket}`);
  return { object, bytes: Buffer.from(await object.Body.transformToByteArray()) };
}

async function* keys(Bucket, Prefix) {
  let ContinuationToken;
  do {
    const page = await s3.send(new ListObjectsV2Command({ Bucket, Prefix, ContinuationToken }));
    for (const item of page.Contents ?? []) yield item.Key;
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
  for await (const key of keys(env.STAGING_BUCKET, prefix)) {
    await add(`table/${key.slice(prefix.length)}`, (await read(env.STAGING_BUCKET, key)).bytes);
  }

  // Listed after the export's point in time, so no row points at a file the copy lacks
  const bundle = bundler(`data/${day}`, send, BUNDLE);
  const pack = async (bucket, group) => {
    const found = await Promise.all(group.map(async (key) => {
      const [{ object, bytes }, { TagSet }] = await Promise.all([
        read(bucket, key),
        s3.send(new GetObjectTaggingCommand({ Bucket: bucket, Key: key })),
      ]);
      return { key, object, bytes, TagSet };
    }));
    for (const { key, object, bytes, TagSet } of found) {
      files.push({
        source: `s3/${bucket}/${key}`, ...(await bundle.add(bytes)), size: bytes.length, sha256: sha256(bytes),
        bucket, key, contentType: object.ContentType, versionId: object.VersionId, tags: TagSet,
      });
    }
  };
  for (const bucket of env.FILE_BUCKETS.split(',')) {
    let group = [];
    for await (const key of keys(bucket)) {
      group.push(key);
      if (group.length === AT_ONCE) {
        await pack(bucket, group);
        group = [];
      }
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
  };
}

async function copyLogs(send, day) {
  const files = [];
  // Eight days for a weekly run, so nothing falls between two copies
  const startTime = Date.now() - 8 * 24 * 3600 * 1000;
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

  await new CloudWatchClient({}).send(new PutMetricDataCommand({
    Namespace: 'AzureCopy', MetricData: [{ MetricName: 'Succeeded', Dimensions: [{ Name: 'Kind', Value: kind }], Value: 1 }],
  }));
  return { kind, files: result.files.length, bytes: result.files.reduce((sum, file) => sum + file.size, 0) };
}
