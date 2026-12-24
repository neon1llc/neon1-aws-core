// dev-guard/lambda/meter-aws.mjs - The meter's AWS calls and its two entry points: jobs, and the owner.

import { CostExplorerClient, GetCostAndUsageCommand } from "@aws-sdk/client-cost-explorer";
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { InvokeCommand, LambdaClient } from "@aws-sdk/client-lambda";
import { DynamoDBDocumentClient, GetCommand, PutCommand, QueryCommand } from "@aws-sdk/lib-dynamodb";
import { randomUUID } from "node:crypto";
import { meter } from "./meter.mjs";

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } });
const table = process.env.METER_TABLE;
const credits = process.env.CREDITS_TABLE;

const read = async (TableName, pk, sk) => (await db.send(new GetCommand({ TableName, Key: { pk, sk }, ConsistentRead: true }))).Item;

const io = {
  get: async (month) => read(table, "MONTH", month),
  // False when another job wrote the row since it was read
  put: async ({ pk: _pk, sk: _sk, ...state }, seen) => {
    try {
      await db.send(new PutCommand({
        TableName: table, Item: { pk: "MONTH", sk: state.month, ...state },
        ...(seen ? { ConditionExpression: "version = :v", ExpressionAttributeValues: { ":v": seen } } : { ConditionExpression: "attribute_not_exists(pk)" }),
      }));
      return true;
    } catch (error) {
      if (error?.name === "ConditionalCheckFailedException") return false;
      throw error;
    }
  },
  // Append only: nothing here rewrites a line
  log: (entry) => db.send(new PutCommand({ TableName: table, Item: { pk: `LOG#${entry.month}`, sk: `${entry.at}#${randomUUID().slice(0, 8)}`, ...entry }, ConditionExpression: "attribute_not_exists(pk)" })),
  logs: async (month, limit = 30) => {
    const out = [];
    let ExclusiveStartKey;
    do {
      const page = await db.send(new QueryCommand({ TableName: table, KeyConditionExpression: "pk = :p", ExpressionAttributeValues: { ":p": `LOG#${month}` }, ScanIndexForward: false, Limit: limit, ExclusiveStartKey }));
      out.push(...page.Items);
      ExclusiveStartKey = limit > 100 ? page.LastEvaluatedKey : undefined;
    } while (ExclusiveStartKey);
    return out.map(({ pk: _pk, sk: _sk, month: _month, ...entry }) => entry);
  },
  dev: (month) => read(table, "DEV", month),
  // Free AI use across all accounts, and the owner's addition to it, both in the credit ledger's table
  pool: async (month) => Number((await read(credits, "CPOOL", month))?.micro ?? 0),
  setPool: (month, addition) => db.send(new PutCommand({ TableName: credits, Item: { pk: "CPOOL", sk: `${month}#added`, ...addition } })),
  tell: async (title, text, dedupeKey) => {
    const out = await new LambdaClient({}).send(new InvokeCommand({ FunctionName: process.env.NOTIFY, Payload: Buffer.from(JSON.stringify({ severity: "important", source: "budgets", title, text, url: process.env.ADMIN_LINK, dedupeKey })) }));
    const reply = out.Payload ? JSON.parse(Buffer.from(out.Payload).toString() || "null") : null;
    if (out.FunctionError || reply?.delivered?.push === "error") throw new Error("neon1-notify failed");
  },
  // One Cost Explorer request ($0.01), by service and environment
  bill: async (Start, End) => {
    const rows = [];
    let NextPageToken;
    do {
      const page = await new CostExplorerClient({}).send(new GetCostAndUsageCommand({ TimePeriod: { Start, End }, Granularity: "MONTHLY", Metrics: ["UnblendedCost"], GroupBy: [{ Type: "DIMENSION", Key: "SERVICE" }, { Type: "TAG", Key: "Environment" }], NextPageToken }));
      for (const time of page.ResultsByTime) for (const g of time.Groups) rows.push({ service: g.Keys[0], dev: g.Keys[1] === "Environment$dev", micro: Math.round(Number(g.Metrics.UnblendedCost.Amount) * 1e6) });
      NextPageToken = page.NextPageToken;
    } while (NextPageToken);
    return rows;
  },
};

const m = meter(io);
export const job = (event) => m.job(event);
export const owner = (event) => m.owner(event);
