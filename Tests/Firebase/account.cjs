// Runs in the emulator: held posts, the code in mail, sign-ins on new devices, new passwords and the contact form.
const assert = require('node:assert');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
initializeApp({ projectId: 'demo-account' });
const db = getFirestore();
const { hold, letGo } = require('./functions/hold');
const mail = require('./functions/mail');
const { make } = require('./functions/account');

(async () => {
  const at = Timestamp.now();
  await db.doc('users/ann').set({ handle: 'ann' });
  await db.doc('users/ann/edges/bob').set({ status: 'friend' });
  await db.doc('posts/P').set({ author: 'ann', audience: 'all', published: at });
  await db.doc('users/bob/home/P').set({ author: 'ann' });
  const audience = async () => (await db.doc('posts/P').get()).get('audience');
  assert.equal(await hold(db, 'P'), 'ann');
  await hold(db, 'P');
  assert.equal(await audience(), 'held');
  assert.equal((await db.doc('users/bob/home/P').get()).exists, false);
  await db.doc('reports/one').set({ post: 'P', status: 'held' });
  await db.doc('reports/two').set({ post: 'P', status: 'held' });
  assert.equal(await letGo(db, 'P', 'one'), null);
  await db.doc('reports/two').update({ status: 'dismissed' });
  assert.equal(await letGo(db, 'P', 'one'), 'ann');
  assert.equal(await audience(), 'all');
  assert.equal((await db.doc('users/bob/home/P').get()).exists, true);
  await hold(db, 'P');
  await db.doc('users/ann').update({ private: true });
  await letGo(db, 'P', 'one');
  assert.equal(await audience(), 'friends');
  assert.equal(await hold(db, 'none'), null);

  const sent = [], notices = [];
  mail.use({ sendMail: async (message) => { sent.push(message); } });
  const auth = {
    getUserByEmail: async (email) => { if (email !== 'ann@example.com') throw new Error('none'); return { uid: 'ann', email }; },
    generatePasswordResetLink: async () => 'https://demo.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=1&lang=en',
    generateVerifyAndChangeEmailLink: async (_from, to) => `https://demo.firebaseapp.com/__/auth/action?to=${to}`,
  };
  const call = make({ db, auth, notify: async (uid, id, fields) => { notices.push([uid, fields.type, fields.text]); } });
  const from = (country, ip = '1.2.3.4') => ({ get: (name) => ({ 'x-country-code': country, 'fastly-client-ip': ip })[name] });
  const ann = { uid: 'ann', token: { email: 'ann@example.com', auth_time: Date.now() / 1000 } };
  const refused = (work, code) => assert.rejects(work, (error) => { assert.equal(error.code, code, error.stack); return true; });
  const enter = (device, country = 'PL') => call(ann, { action: 'signedIn', device, model: 'iPhone <b>', system: 'iOS 27', lang: 'pl', zone: 'Europe/Warsaw' }, from(country));

  const { code, on } = await call(ann, { action: 'code', lang: 'pl' });
  assert.ok(on && /^[DSMLW]{9}[1-9]$/.test(code), code);
  assert.equal((await call(ann, { action: 'code', lang: 'pl' })).code, code);
  await enter('one');
  await enter('one');
  assert.equal(sent.length, 0);
  await enter('two', 'DE');
  assert.deepEqual([sent.length, notices], [1, [['ann', 'login', 'iPhone <b> · DE']]]);
  assert.equal(sent[0].to, 'ann@example.com');
  const words = code.slice(0, 9).split('').map((c, i) => mail.WORDS.pl.strokes[c] + (i + 1 === Number(code[9]) ? ' (pomarańczowa)' : '')).join(', ');
  for (const part of ['#f24613;font-size:0', 'Niemcy', 'Europe/Warsaw', '&#60;b&#62;']) assert.ok(sent[0].html.includes(part), part);
  assert.ok(sent[0].text.includes(words) && !sent[0].html.includes('<b>'));
  assert.equal((await call(ann, { action: 'logins' })).items.length, 2);
  // After signing the others out this device is still known, the others are new again.
  await call(ann, { action: 'forgetOthers', device: 'one' });
  await enter('one');
  assert.equal(sent.length, 1);
  await enter('two');
  assert.equal(sent.length, 2);
  // Only the back office gives a new one.
  assert.equal((await call(ann, { action: 'code', lang: 'pl', renew: true })).code, code);
  assert.notEqual((await mail.codeOf(db, 'ann', { renew: true })).code, code);

  sent.length = 0;
  assert.deepEqual(await call(null, { action: 'reset', email: 'nobody@example.com' }, from('PL')), { sent: true });
  assert.equal(sent.length, 0);
  for (let i = 0; i < 5; i += 1) await call(null, { action: 'reset', email: 'ann@example.com' }, from('PL'));
  assert.equal(sent.length, 3);
  assert.ok(sent[0].text.includes('https://whostrendy.com/__/auth/action?mode=resetPassword&oobCode=1&lang=pl'));
  await call(ann, { action: 'changeEmail', email: 'new@example.com' }, from('PL'));
  assert.ok(sent[3].to === 'new@example.com' && !sent[3].text.includes(`${mail.WORDS.pl.code}:`)); // not proven to be theirs yet
  await refused(call({ ...ann, token: { ...ann.token, auth_time: 1 } }, { action: 'changeEmail', email: 'a@b.co' }, from('PL')), 'failed-precondition');
  await refused(call(null, { action: 'code' }), 'unauthenticated');
  await refused(call(null, { action: 'constructor' }), 'invalid-argument');

  const form = { action: 'contact', topic: 'privacy', email: 'guest@example.com', message: 'Proszę o moje dane.', lang: 'pl' };
  assert.deepEqual(await call(null, { ...form, website: 'x' }, from('PL')), { ok: true });
  assert.equal((await db.collection('support').get()).size, 0);
  await refused(call(null, { ...form, email: 'guest' }, from('PL')), 'invalid-argument');
  await refused(call(null, { ...form, message: 'x'.repeat(3001) }, from('PL')), 'invalid-argument');
  for (let i = 0; i < 5; i += 1) await call(null, form, from('PL', '9.9.9.9'));
  await refused(call(null, form, from('PL', '9.9.9.9')), 'resource-exhausted');
  const written = (await db.collection('support').get()).docs[0].data();
  assert.deepEqual([written.uid, written.email, written.subject, written.status], [null, 'guest@example.com', 'Dane osobowe', 'open']);
  assert.ok(!(await db.collection('limits').get()).docs.some((row) => JSON.stringify([row.id, row.data()]).includes('9.9.9.9')));
  mail.use(null);
  assert.deepEqual(await call(null, { action: 'reset', email: 'ann@example.com' }, from('PL')), { sent: false, on: false });
  console.log('account passed');
})().catch((error) => { console.error(error); process.exit(1); });
