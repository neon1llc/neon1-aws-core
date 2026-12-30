import test from 'node:test';
import assert from 'node:assert/strict';
import { Decrypter, generateIdentity, identityToRecipient } from 'age-encryption';
import { scrub, seal, blobName, bundler, skipReason } from './lib.mjs';

test('scrub removes addresses, tokens, and query secrets', () => {
  const line = 'user a.b+x@example.com from 203.0.113.9 and 2001:db8::1 sent Bearer abcdefgh12345 eyJhbGciOi.eyJzdWIi.sig ?code=123456&x=1 +15555550123';
  const out = scrub(line);
  for (const secret of ['example.com', '203.0.113.9', '2001:db8', 'abcdefgh', 'eyJ', '123456', '5555550123']) assert.ok(!out.includes(secret), secret);
  assert.ok(out.includes('&x=1'));
});

test('scrub leaves clock times and versions alone', () => {
  assert.equal(scrub('2026-12-29T12:30:45.123Z v1.2.3 took 45ms'), '2026-12-29T12:30:45.123Z v1.2.3 took 45ms');
});

test('scrub handles the edges', () => {
  const cases = {
    'blocked 203.0.113.9.': '203.0.113',
    'ip:2001:db8:85a3::8a2e:370:7334': '8a2e',
    'josé@exämple.com wrote': 'exämple',
    'to jane%2540x.com': 'x.com',
    "mary.o'brien@example.com": 'mary',
    '{"password":"hunter2","token":"abc123"}': 'hunter2',
    'GET /bug/r1/k9Xq2/image': 'k9Xq2',
    'call +442071838750': '2071838750',
    'source:2001:db8::1': '2001:db8',
    'remote:2001:db8:1:2:3:4:5:6': '2001:db8',
    'q=2001%3Adb8%3A%3A1': 'db8',
    'p=%2B15555550123': '5555550123',
  };
  for (const [line, secret] of Object.entries(cases)) assert.ok(!scrub(line).includes(secret), line);
});

test('only files the app blocks, or that are gone, are left out', () => {
  const denied = { name: 'AccessDenied' };
  assert.equal(skipReason({ name: 'NoSuchKey' }, 't/a', []), 'deleted during the run');
  assert.match(skipReason(denied, 't/a', [{ Key: 'GuardDutyMalwareScanStatus', Value: 'THREATS_FOUND' }]), /THREATS_FOUND/);
  assert.equal(skipReason(denied, 't/a', [{ Key: 'GuardDutyMalwareScanStatus', Value: 'NO_THREATS_FOUND' }]), null);
  assert.equal(skipReason(denied, 'other/a', []), null);
  assert.equal(skipReason(denied, 't/a', undefined), null);
  assert.equal(skipReason({ name: 'SlowDown' }, 't/a', []), null);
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
