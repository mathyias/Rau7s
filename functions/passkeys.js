// Passkeys (WebAuthn): signing in with Face ID instead of a password, in the app and on whostrendy.com/admin.
// Only public keys are kept, in passkeys/{credential id}; the rules let nobody read or write them from outside.
const { Timestamp } = require('firebase-admin/firestore');
const { randomBytes } = require('crypto');
const { HttpsError } = require('firebase-functions/v2/https');
const web = require('@simplewebauthn/server');

const rpID = 'whostrendy.com';
const origin = 'https://whostrendy.com';
const LIMIT = 10, MINUTES = 5;

const own = (db, uid) => db.collection('passkeys').where('uid', '==', uid);
const has = async (db, uid) => !(await own(db, uid).limit(1).get()).empty;
const isStaff = async (db, uid) => (await db.doc(`admins/${uid}`).get()).exists;
const fail = (code, message) => { throw new HttpsError(code, message); };
const short = (value, most) => (typeof value === 'string' && value.length > 0 && value.length <= most ? value : null);

/// Every question is asked once and answered within a few minutes. The ones never answered are cleared by the database (ttl).
async function ask(db, kind, uid, challenge) {
  const id = randomBytes(24).toString('base64url');
  await db.doc(`passkeyChallenges/${id}`).set({ kind, uid, challenge, expires: Timestamp.fromMillis(Date.now() + MINUTES * 60000) });
  return id;
}

async function answered(db, kind, uid, id) {
  if (!short(id, 64) || !/^[\w-]+$/.test(id)) return fail('invalid-argument', 'Expired.');
  const ref = db.doc(`passkeyChallenges/${id}`);
  const asked = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (snap.exists) tx.delete(ref);
    return snap.data();
  });
  if (!asked || asked.kind !== kind || asked.uid !== uid || asked.expires.toMillis() < Date.now()) fail('deadline-exceeded', 'Expired.');
  return asked.challenge;
}

/// Whoever knows only the password of an account of the back office must not be able to give it another key or take one away.
async function guard(db, me) {
  if (await isStaff(db, me.uid) && await has(db, me.uid) && me.token.passkey !== true) fail('permission-denied', 'Sign in with your passkey first.');
}

function make({ db, auth, told = async () => {} }) {
  // Somebody signed in with a passkey gets a token of ours that says so.
  const sign = (uid) => auth.createCustomToken(uid, { passkey: true });
  let signs = false;

  const actions = {
    // Whether the server may sign tokens at all. Asked before a key is made, so that nobody is left with one that opens nothing.
    ready: async () => {
      if (!signs) {
        try { await sign('check'); signs = true; } catch (error) { console.error('cannot sign tokens', error.message); }
      }
      return { ready: signs };
    },

    registerOptions: async (me) => {
      await guard(db, me);
      if (!(await actions.ready()).ready) fail('unavailable', 'Passkeys are not available.');
      const keys = await own(db, me.uid).get();
      if (keys.size >= LIMIT) fail('resource-exhausted', 'Too many passkeys.');
      const user = await db.doc(`users/${me.uid}`).get();
      const options = await web.generateRegistrationOptions({
        rpName: 'Trendy', rpID, userID: new Uint8Array(Buffer.from(me.uid)), userName: me.token.email || user.get('handle') || 'Trendy',
        userDisplayName: user.get('name') || '', attestationType: 'none', excludeCredentials: keys.docs.map((k) => ({ id: k.id })),
        authenticatorSelection: { residentKey: 'required', userVerification: 'required' },
      });
      return { id: await ask(db, 'register', me.uid, options.challenge), options };
    },

    register: async (me, body) => {
      await guard(db, me);
      const expectedChallenge = await answered(db, 'register', me.uid, body.id);
      const result = await web.verifyRegistrationResponse({
        response: body.response, expectedChallenge, expectedOrigin: origin, expectedRPID: rpID, requireUserVerification: true,
      }).catch(() => null);
      if (!result?.verified) fail('permission-denied', 'Not verified.');
      const { credential, credentialBackedUp } = result.registrationInfo;
      // create, not set: a key that is somebody's already stays theirs.
      await db.doc(`passkeys/${credential.id}`).create({
        uid: me.uid, key: Buffer.from(credential.publicKey).toString('base64url'), counter: credential.counter,
        synced: credentialBackedUp, name: short(body.name, 60) ?? 'Passkey', created: Timestamp.now(), used: null,
      });
      await told(me.uid, me.token.email);
      return { ok: true, token: await sign(me.uid) };
    },

    loginOptions: async () => {
      const options = await web.generateAuthenticationOptions({ rpID, userVerification: 'required' });
      return { id: await ask(db, 'login', null, options.challenge), options };
    },

    login: async (_me, body) => {
      const expectedChallenge = await answered(db, 'login', null, body.id);
      const id = short(body.response?.id, 1400);
      const ref = id && /^[\w-]+$/.test(id) ? db.doc(`passkeys/${id}`) : null;
      const key = ref && (await ref.get()).data();
      if (!key) fail('not-found', 'Unknown passkey.');
      const result = await web.verifyAuthenticationResponse({
        response: body.response, expectedChallenge, expectedOrigin: origin, expectedRPID: rpID, requireUserVerification: true,
        credential: { id, publicKey: new Uint8Array(Buffer.from(key.key, 'base64url')), counter: key.counter },
      }).catch(() => null);
      if (!result?.verified) fail('permission-denied', 'Not verified.');
      // A token for an account that is gone would make it anew.
      const user = await auth.getUser(key.uid).catch(() => null);
      if (!user) fail('not-found', 'Unknown passkey.');
      if (user.disabled) fail('permission-denied', 'Account disabled.');
      await ref.update({ counter: result.authenticationInfo.newCounter, used: Timestamp.now() });
      return { token: await sign(key.uid) };
    },

    list: async (me) => ({
      items: (await own(db, me.uid).get()).docs.sort((a, b) => a.get('created').toMillis() - b.get('created').toMillis())
        .map((k) => ({ id: k.id, name: k.get('name'), created: k.get('created').toMillis(), used: k.get('used')?.toMillis() ?? null })),
    }),

    remove: async (me, body) => {
      await guard(db, me);
      const ref = short(body.key, 1400) && /^[\w-]+$/.test(body.key) ? db.doc(`passkeys/${body.key}`) : null;
      if (!ref || (await ref.get()).get('uid') !== me.uid) fail('not-found', 'Unknown passkey.');
      await ref.delete();
      return { ok: true };
    },

    // Signs everybody out of the account and lets only the one who asked back in.
    signOutOthers: async (me, body) => {
      if (!(await actions.ready()).ready) fail('unavailable', 'Not available.');
      await auth.revokeRefreshTokens(me.uid);
      // They get no notifications any more either.
      for (const device of (await db.collection(`users/${me.uid}/devices`).get()).docs) if (device.id !== body.keep) await device.ref.delete();
      return { token: await auth.createCustomToken(me.uid, me.token.passkey === true ? { passkey: true } : {}) };
    },
  };
  const open = new Set(['ready', 'loginOptions', 'login']);

  return async (me, body) => {
    const action = Object.hasOwn(actions, body?.action) ? actions[body.action] : null;
    if (!action) fail('invalid-argument', 'Unknown action.');
    if (!me && !open.has(body.action)) fail('unauthenticated', 'Sign in first.');
    return action(me ? { uid: me.uid, token: me.token ?? {} } : null, body);
  };
}

/// What an account being deleted leaves behind here.
async function forget(db, uid) {
  for (const key of (await own(db, uid).get()).docs) await key.ref.delete();
}

module.exports = { make, forget, has };
