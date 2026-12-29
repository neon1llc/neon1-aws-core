// lib.mjs - The parts of the copy that need no AWS: scrubbing, sealing, and naming
import { createHash } from 'node:crypto';
import { Encrypter } from 'age-encryption';

export const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex');

const RULES = [
  [/[A-Za-z0-9._%+-]+(@|%40)[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[email]'],
  [/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*/g, '[token]'],
  [/\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{8,}/g, '$1 [token]'],
  [/\b((?:token|code|secret|password|signature|x-amz-[a-z-]+)=)[^&\s"']+/gi, '$1[removed]'],
  [/(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])/g, '[ip]'],
  // IPv6, full or with ::, but not a clock time such as 12:30:45
  [/(?<![\w:])(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}(?![\w:])/gi, '[ip]'],
  [/(?<![\w:])(?:[0-9a-f]{1,4}:){0,6}[0-9a-f]{0,4}::(?:[0-9a-f]{1,4}:){0,6}[0-9a-f]{0,4}(?![\w:])/gi, '[ip]'],
  [/(?<![\w+])\+1\d{10}(?!\d)/g, '[phone]'],
];

export const scrub = (text) => RULES.reduce((out, [pattern, label]) => out.replace(pattern, label), text);

export async function seal(bytes, recipient) {
  const encrypter = new Encrypter();
  encrypter.addRecipient(recipient);
  return encrypter.encrypt(bytes);
}

// Blob names carry no file or client names; the sealed manifest maps them back
export const blobName = (prefix, source) => `${prefix}/${sha256(Buffer.from(source)).slice(0, 32)}.age`;

// Packs files end to end into blobs of at least `limit` bytes; add() says where each one landed
export function bundler(prefix, send, limit) {
  let parts = [];
  let size = 0;
  let count = 0;
  const name = () => blobName(prefix, `bundle/${count}`);
  const flush = async () => {
    if (!parts.length) return;
    await send(name(), Buffer.concat(parts));
    count += 1;
    parts = [];
    size = 0;
  };
  const add = async (bytes) => {
    const at = { blob: name(), offset: size };
    parts.push(bytes);
    size += bytes.length;
    if (size >= limit) await flush();
    return at;
  };
  return { add, flush };
}
