import test from 'node:test';
import assert from 'node:assert/strict';
import { Decrypter, generateIdentity, identityToRecipient } from 'age-encryption';
import { scrub, seal, blobName, bundler } from './lib.mjs';

test('scrub removes addresses, tokens, and query secrets', () => {
  const line = 'user a.b+x@example.com from 203.0.113.9 and 2001:db8::1 sent Bearer abcdefgh12345 eyJhbGciOi.eyJzdWIi.sig ?code=123456&x=1 +15555550123';
  const out = scrub(line);
  for (const secret of ['example.com', '203.0.113.9', '2001:db8', 'abcdefgh', 'eyJ', '123456', '5555550123']) assert.ok(!out.includes(secret), secret);
  assert.ok(out.includes('&x=1'));
});

test('scrub leaves clock times and versions alone', () => {
  assert.equal(scrub('2026-12-29T12:30:45.123Z v1.2.3 took 45ms'), '2026-12-29T12:30:45.123Z v1.2.3 took 45ms');
});

test('sealed bytes open only with the private key', async () => {
  const identity = await generateIdentity();
  const sealed = await seal(Buffer.from('hello'), await identityToRecipient(identity));
  assert.ok(!Buffer.from(sealed).includes('hello'));
  const decrypter = new Decrypter();
  decrypter.addIdentity(identity);
  assert.equal(Buffer.from(await decrypter.decrypt(sealed)).toString(), 'hello');
});

test('blob names hide the source name', () => {
  assert.doesNotMatch(blobName('data/x', 's3/bucket/client-name.pdf'), /client/);
});

test('bundles give each file back from where they say it is', async () => {
  const sent = new Map();
  const bundle = bundler('data/day', async (name, bytes) => sent.set(name, bytes), 10);
  const files = ['aaaa', '', 'bbbbbbbb', 'cc'].map((text) => Buffer.from(text));
  const at = [];
  for (const file of files) at.push(await bundle.add(file));
  await bundle.flush();
  assert.equal(sent.size, 2);
  for (const [n, { blob, offset }] of at.entries()) assert.deepEqual(sent.get(blob).subarray(offset, offset + files[n].length), files[n]);
});
