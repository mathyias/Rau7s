// Runs in the emulator: passkeys with an authenticator made of a few lines, and the gate of the back office.
const assert = require('node:assert');
const { createHash, generateKeyPairSync, randomBytes, sign } = require('node:crypto');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
initializeApp({ projectId: 'demo-passkeys' });
const db = getFirestore();
const passkeys = require('./functions/passkeys');

const b64 = (bytes) => Buffer.from(bytes).toString('base64url');
const sha = (data) => createHash('sha256').update(data).digest();
const word = (n, size) => { const b = Buffer.alloc(size); b.writeUIntBE(n, 0, size); return b; };

function device({ origin = 'https://whostrendy.com', rp = 'whostrendy.com', flags = 0x5 } = {}) {
  const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
  const { x, y } = publicKey.export({ format: 'jwk' });
  const id = randomBytes(20);
  let count = 0;
  const client = (type, challenge) => Buffer.from(JSON.stringify({ type, challenge, origin, crossOrigin: false }));
  const head = (extra) => Buffer.concat([sha(rp), Buffer.from([flags | extra]), word(count += 1, 4)]);
  return {
    id: b64(id),
    create(challenge) {
      const cose = Buffer.concat([Buffer.from('a5010203262001215820', 'hex'), Buffer.from(x, 'base64url'), Buffer.from('225820', 'hex'), Buffer.from(y, 'base64url')]);
      const data = Buffer.concat([head(0x40), Buffer.alloc(16), word(id.length, 2), id, cose]);
      const attestation = Buffer.concat([Buffer.from('a363666d74646e6f6e656761747453746d74a068617574684461746158', 'hex'), word(data.length, 1), data]);
      return { id: b64(id), rawId: b64(id), type: 'public-key', clientExtensionResults: {},
        response: { clientDataJSON: b64(client('webauthn.create', challenge)), attestationObject: b64(attestation) } };
    },
    get(challenge) {
      const info = client('webauthn.get', challenge), data = head(0);
      return { id: b64(id), rawId: b64(id), type: 'public-key', clientExtensionResults: {},
        response: { clientDataJSON: b64(info), authenticatorData: b64(data), signature: b64(sign('sha256', Buffer.concat([data, sha(info)]), privateKey)) } };
    },
  };
}

(async () => {
  const gone = new Set(), revoked = [];
  const auth = {
    createCustomToken: async (uid, claims) => ({ uid, ...claims }),
    getUser: async (uid) => { if (gone.has(uid)) throw new Error('none'); return { disabled: uid === 'blocked' }; },
    revokeRefreshTokens: async (uid) => revoked.push(uid),
  };
  const call = passkeys.make({ db, auth });
  const ann = { uid: 'ann', token: { email: 'ann@example.com' } }, bob = { uid: 'bob', token: {} };
  const refused = (work, code) => assert.rejects(work, (error) => { assert.equal(error.code, code, error.stack); return true; });
  const add = async (me, key) => {
    const { id, options } = await call(me, { action: 'registerOptions' });
    return call(me, { action: 'register', id, name: 'iPhone', response: key.create(options.challenge) });
  };
  const enter = async (key) => {
    const { id, options } = await call(null, { action: 'loginOptions' });
    return call(null, { action: 'login', id, response: key.get(options.challenge) });
  };

  const phone = device();
  assert.deepEqual((await add(ann, phone)).token, { uid: 'ann', passkey: true });
  assert.deepEqual((await enter(phone)).token, { uid: 'ann', passkey: true });
  const { items } = await call(ann, { action: 'list' });
  assert.ok(items.length === 1 && items[0].name === 'iPhone' && items[0].used > 0);
  assert.equal((await call(bob, { action: 'list' })).items.length, 0);

  // Nothing is answered twice, late, with somebody else's question or without signing in.
  const asked = await call(null, { action: 'loginOptions' });
  const answer = phone.get(asked.options.challenge);
  await call(null, { action: 'login', id: asked.id, response: answer });
  await refused(call(null, { action: 'login', id: asked.id, response: answer }), 'deadline-exceeded');
  const late = await call(null, { action: 'loginOptions' });
  await db.doc(`passkeyChallenges/${late.id}`).update({ expires: Timestamp.fromMillis(Date.now() - 1) });
  await refused(call(null, { action: 'login', id: late.id, response: phone.get(late.options.challenge) }), 'deadline-exceeded');
  const hers = await call(ann, { action: 'registerOptions' });
  await refused(call(bob, { action: 'register', id: hers.id, response: device().create(hers.options.challenge) }), 'deadline-exceeded');
  for (const action of ['registerOptions', 'register', 'list', 'remove', 'signOutOthers']) await refused(call(null, { action }), 'unauthenticated');
  for (const action of ['toString', '__proto__', undefined]) await refused(call(ann, { action }), 'invalid-argument');

  // Another site, no Face ID, a forged signature, an unknown key, somebody else's key.
  await refused(add(bob, device({ origin: 'https://evil.example' })), 'permission-denied');
  await refused(add(bob, device({ flags: 0x1 })), 'permission-denied');
  await refused(enter(device()), 'not-found');
  const forged = await call(null, { action: 'loginOptions' });
  await refused(call(null, { action: 'login', id: forged.id, response: { ...device().get(forged.options.challenge), id: phone.id, rawId: phone.id } }), 'permission-denied');
  await assert.rejects(add(bob, phone));
  await refused(call(bob, { action: 'remove', key: phone.id }), 'not-found');

  // Accounts that are blocked or gone.
  const other = device();
  await add({ uid: 'blocked', token: {} }, other);
  await refused(enter(other), 'permission-denied');
  gone.add('ann');
  await refused(enter(phone), 'not-found');
  gone.delete('ann');

  // The back office: once it has a key, the password alone neither adds one nor takes it away.
  await db.doc('admins/boss').set({ role: 'admin' });
  const boss = { uid: 'boss', token: {} }, sure = { uid: 'boss', token: { passkey: true } }, key = device();
  await add(boss, key);
  await refused(call(boss, { action: 'registerOptions' }), 'permission-denied');
  await refused(call(boss, { action: 'remove', key: key.id }), 'permission-denied');
  await add(sure, device());
  await call(sure, { action: 'remove', key: key.id });
  const { gate } = require('./functions/admin');
  const now = Date.now(), at = (hours) => ({ passkey: true, auth_time: now / 1000 - hours * 3600 });
  assert.deepEqual([gate({}, false, now), gate({ auth_time: now / 1000 }, true, now), gate(at(1), true, now), gate(at(13), true, now)], ['setup', 'passkey', 'open', 'passkey']);

  for (const device of ['here', 'lost']) await db.doc(`users/ann/devices/${device}`).set({ lang: 'en' });
  assert.deepEqual((await call(ann, { action: 'signOutOthers', keep: 'here' })).token, { uid: 'ann' });
  assert.deepEqual(revoked, ['ann']);
  assert.deepEqual((await db.collection('users/ann/devices').get()).docs.map((d) => d.id), ['here']);
  await passkeys.forget(db, 'ann');
  assert.equal(await passkeys.has(db, 'ann'), false);
  console.log('passkeys passed');
})().catch((error) => { console.error(error); process.exit(1); });
