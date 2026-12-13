import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createECDH, hkdfSync, createDecipheriv, randomBytes } from 'node:crypto';
import { readAttempt, encryptedCallback, credentialOptions, encode, decode } from '../auth/protocol.js';
const state = '11111111-1111-1111-1111-11111111111122222222-2222-2222-2222-222222222222';
const client = createECDH('prime256v1');
client.setPrivateKey(Buffer.from('00'.repeat(31) + '01', 'hex'));
const url = new URL(`https://folog-auth-itaru372s-projects.vercel.app/?state=${state}&key=${encode(client.getPublicKey())}&mode=signin`);
const fixture = { access_token: 'fixture-access-token', refresh_token: 'fixture-refresh-token', expires_in: 3600, user: { id: '33333333-3333-3333-3333-333333333333' } };
test('WebCrypto envelope interoperates with standard ECDH/HKDF/AES-GCM', async () => {
  const callback = new URL(await encryptedCallback(readAttempt(url), fixture));
  assert.equal(callback.protocol, 'folog:');
  assert.equal(callback.hostname, 'auth');
  assert.equal(callback.searchParams.get('state'), state);
  assert.ok(!callback.href.includes(fixture.access_token));
  assert.ok(!callback.href.includes(fixture.refresh_token));
  const envelope = JSON.parse(Buffer.from(callback.hash.slice(1), 'base64url'));
  const key = Buffer.from(hkdfSync('sha256', client.computeSecret(Buffer.from(envelope.key, 'base64url')), Buffer.from(state), Buffer.from('FoLog web auth v1'), 32));
  const box = Buffer.from(envelope.box, 'base64url');
  const decrypt = (key, value, aad) => {
    const cipher = createDecipheriv('aes-256-gcm', key, value.subarray(0,12));
    cipher.setAAD(Buffer.from(aad)); cipher.setAuthTag(value.subarray(-16));
    return Buffer.concat([cipher.update(value.subarray(12,-16)),cipher.final()]);
  };
  assert.deepEqual(JSON.parse(decrypt(key,box,state)), fixture);
  const corrupted = Buffer.from(box); corrupted[13] ^= 1;
  assert.throws(() => decrypt(key,corrupted,state));
  assert.throws(() => decrypt(key,box,'other-attempt'));
});
test('ambiguous or malformed requests are refused', () => {
  for (const changed of [`${url}&state=x`,`${url}&key=x`,`${url}&redirect=https://evil.test`,url.href.replace('mode=signin','mode=unknown'),url.href.replace(state,'short')]) assert.throws(()=>readAttempt(new URL(changed)));
});
test('WebAuthn option conversion requires verification and discoverability', () => {
  const input = { challenge: encode(new Uint8Array([1,2,3])), user: { id: encode(new Uint8Array([4,5])) }, excludeCredentials:[{id:encode(new Uint8Array([6])),type:'public-key'}] };
  const options = credentialOptions(input,true);
  assert.deepEqual([...options.challenge],[1,2,3]);
  assert.deepEqual([...options.user.id],[4,5]);
  assert.equal(options.authenticatorSelection.userVerification,'required');
  assert.equal(options.authenticatorSelection.residentKey,'required');
  assert.equal(credentialOptions({challenge:input.challenge},false).userVerification,'required');
});
test('encode handles large buffers without call stack overflow and round-trips random payloads', async () => {
  const big = randomBytes(200 * 1024);
  const encoded = encode(big);
  assert.deepEqual(decode(encoded), new Uint8Array(big));
  for (let i = 0; i < 20; i++) {
    const attempt = readAttempt(url);
    const session = {
      access_token: encode(randomBytes(24)),
      refresh_token: encode(randomBytes(24)),
      expires_in: 3600,
      user: { id: '33333333-3333-3333-3333-333333333333' }
    };
    const cb = new URL(await encryptedCallback(attempt, session));
    const envelope = JSON.parse(Buffer.from(cb.hash.slice(1), 'base64url'));
    const key = Buffer.from(hkdfSync('sha256', client.computeSecret(Buffer.from(envelope.key, 'base64url')), Buffer.from(state), Buffer.from('FoLog web auth v1'), 32));
    const box = Buffer.from(envelope.box, 'base64url');
    const cipher = createDecipheriv('aes-256-gcm', key, box.subarray(0, 12));
    cipher.setAAD(Buffer.from(state));
    cipher.setAuthTag(box.subarray(-16));
    const plain = JSON.parse(Buffer.concat([cipher.update(box.subarray(12, -16)), cipher.final()]));
    assert.deepEqual(plain, session);
  }
});
