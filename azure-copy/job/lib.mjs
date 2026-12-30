// lib.mjs - The parts of the copy that need no AWS: scrubbing, sealing, and naming
import { createHash } from 'node:crypto';
import { Encrypter } from 'age-encryption';

export const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex');

const RULES = [
  // Colons and plus signs written for a URL, so the address and phone rules below can see them
  [/%3A/gi, ':'],
  [/%2B/gi, '+'],
  [/[\p{L}\p{N}._%+'-]{1,64}(@|%40|%2540)[\p{L}\p{N}.-]+\.\p{L}{2,}/giu, '[email]'],
  [/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*/g, '[token]'],
  [/\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{8,}/g, '$1 [token]'],
  [/\b((?:token|code|secret|password|signature|x-amz-[a-z-]+)=)[^&\s"']+/gi, '$1[removed]'],
  [/(\\?"(?:password|secret|token|otp|authorization|cookie)\\?"\s*:\s*\\?")[^"\\]+/gi, '$1[removed]'],
  // One-time links carry their code in the path
  [/(\/(?:bug\/[^/\s"']+|go)\/)[^/\s"'?]+/g, '$1[removed]'],
  [/(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?!\d|\.\d)/g, '[ip]'],
  // IPv6, full or with ::, but not a clock time such as 12:30:45. A label such as "ip:" may come before it
  [/(?<![0-9a-z_])(?<!(?<![0-9a-z_])[0-9a-f]{1,4}:)(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}(?![\w:])/gi, '[ip]'],
  [/(?<![0-9a-z_])(?<!(?<![0-9a-z_])[0-9a-f]{1,4}:)(?:[0-9a-f]{1,4}:){0,6}[0-9a-f]{0,4}::(?:[0-9a-f]{1,4}:){0,6}[0-9a-f]{0,4}(?![\w:])/gi, '[ip]'],
  [/(?<![\w+])\+\d{8,15}(?!\d)/g, '[phone]'],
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

// Why a file is left out of a copy, or null when the error must stop the run
export function skipReason(error, key, tags) {
  if (error.name === 'NoSuchKey') return 'deleted during the run';
  if (!tags) return null;
  const scan = tags.find((tag) => tag.Key === 'GuardDutyMalwareScanStatus')?.Value;
  if (error.name === 'AccessDenied' && key.startsWith('t/') && scan !== 'NO_THREATS_FOUND') return `not scanned clean: ${scan ?? 'no result yet'}`;
  return null;
}
