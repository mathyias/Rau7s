// Runs in the emulator: held posts, the code in mail, sign-ins on new devices, new passwords and the contact form.
const assert = require('node:assert');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
initializeApp({ projectId: 'demo-account' });
const db = getFirestore();
const { hold, letGo } = require('./functions/hold');
const mail = require('./functions/mail');
const { make } = require('./functions/account');

// A chain like the one of the App Store, made here.
function store() {
  const { execFileSync } = require('node:child_process'), fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto');
  const dir = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'chain-')), at = (name) => path.join(dir, name);
  const run = (...args) => execFileSync('openssl', args, { stdio: 'pipe' });
  const make = (name, by, more) => {
    run('ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', at(name + '.key'));
    run('req', '-new', '-key', at(name + '.key'), '-subj', '/CN=' + name, '-out', at(name + '.csr'));
    fs.writeFileSync(at(name + '.ext'), more);
    run('x509', '-req', '-in', at(name + '.csr'), '-days', '30', '-extfile', at(name + '.ext'), '-out', at(name + '.pem'), '-set_serial', String(name.length),
      ...(by ? ['-CA', at(by + '.pem'), '-CAkey', at(by + '.key')] : ['-signkey', at(name + '.key')]));
    return new crypto.X509Certificate(fs.readFileSync(at(name + '.pem')));
  };
  const root = make('root', null, 'basicConstraints=CA:TRUE');
  const middle = make('middle', 'root', 'basicConstraints=CA:TRUE\n1.2.840.113635.100.6.2.1=ASN1:NULL');
  const leaf = make('leafy', 'middle', '1.2.840.113635.100.6.11.1=ASN1:NULL'), plain = make('plain12', 'middle', 'basicConstraints=CA:FALSE');
  const sign = (cert, key) => (body) => {
    const code = (v) => Buffer.from(JSON.stringify(v)).toString('base64url');
    const said = `${code({ alg: 'ES256', x5c: [cert, middle, root].map((c) => c.raw.toString('base64')) })}.${code({ signedDate: Date.now(), ...body })}`;
    return `${said}.${crypto.sign('sha256', Buffer.from(said), { key: fs.readFileSync(at(key + '.key')), dsaEncoding: 'ieee-p1363' }).toString('base64url')}`;
  };
  return { root: root.fingerprint256, sign: sign(leaf, 'leafy'), unmarked: sign(plain, 'plain12') };
}

async function badges(refused) {
  const verify = require('./functions/verify'), shop = store(), notices = [], day = 86400000;
  const notify = async (uid, id, fields) => { notices.push([uid, fields.type]); };
  const photos = new Set(['cat']), live = { there: async (uid) => photos.has(uid), drop: async (uid) => { photos.delete(uid); } };
  let made = new Date(Date.now() - 40 * day).toUTCString();
  const call = make({ db, auth: { getUser: async () => ({ metadata: { creationTime: made } }) }, notify, root: shop.root, live });
  const as = (uid, action, more = {}) => call({ uid, token: {} }, { action, ...more });
  const sale = (more = {}) => ({ bundleId: 'pl.rauls', productId: 'pl.rauls.plus.month', originalTransactionId: '100', expiresDate: Date.now() + 30 * day, ...more });
  const person = async (uid) => (await db.doc(`users/${uid}`).get()).data();
  for (const uid of ['cat', 'dan']) await db.doc(`users/${uid}`).set({ name: uid, handle: uid });
  const ask = { kind: 'creator', link: 'https://www.example.com/cat', second: 'https://press.example.org/cat', about: 'Śpiewam covery od dziesięciu lat.' };
  await refused(as('cat', 'verifyApply', ask), 'failed-precondition'); // not open yet
  await verify.set(db, { open: true, paid: true }, 'boss');
  await refused(as('cat', 'verifyApply', ask), 'failed-precondition'); // no Trendy+

  const good = shop.sign(sale()), [head, , end] = good.split('.');
  const forged = `${head}.${Buffer.from(JSON.stringify(sale({ expiresDate: Date.now() + 900 * day }))).toString('base64url')}.${end}`;
  assert.equal(verify.receipt(good), null); // the root is not Apple's
  for (const bad of [forged, shop.unmarked(sale()), shop.sign(sale({ bundleId: 'other.app' })), shop.sign(sale({ productId: 'x' })), '', 'a.b.c']) {
    await refused(as('cat', 'verifyPay', { receipt: bad }), 'failed-precondition');
  }
  const bought = await as('cat', 'verifyPay', { receipt: good });
  assert.deepEqual([bought.plus, bought.status, bought.badge], [true, 'new', false]); // Trendy+ at once, the badge not yet
  await refused(as('dan', 'verifyPay', { receipt: good }), 'failed-precondition'); // one purchase, one account

  // The account has to stand on its own first; each thing that is missing is named.
  const missing = async () => (await as('cat', 'verification')).needs.filter((n) => !n.ok).map((n) => n.id);
  const no1 = async (more, why) => assert.rejects(as('cat', 'verifyApply', { ...ask, ...more }), (error) => { assert.equal(error.message, why); return true; });
  assert.deepEqual(await missing(), ['profile', 'posts', 'key']);
  await no1({}, 'needs');
  await db.doc('users/cat').update({ bio: 'Hej', avatarFile: 'X' });
  for (let i = 0; i < 5; i += 1) await db.doc(`posts/cat${i}`).set({ author: 'cat' });
  await db.doc('passkeys/K').set({ uid: 'cat' });
  await db.doc('reports/bad').set({ author: 'cat', status: 'removed', handled: Timestamp.now() });
  assert.deepEqual(await missing(), ['clean']);
  await db.doc('reports/bad').update({ handled: Timestamp.fromMillis(Date.now() - 100 * day) });
  made = new Date().toUTCString();
  assert.deepEqual(await missing(), ['age']);
  made = new Date(Date.now() - 40 * day).toUTCString();
  await db.collection('limits').get().then((all) => Promise.all(all.docs.map((row) => row.ref.delete())));
  await no1({ link: 'javascript:1' }, 'link');
  await no1({ second: 'https://example.com/other' }, 'link');
  await no1({ about: 'Cześć' }, 'form');
  photos.clear();
  await no1({}, 'live');
  photos.add('cat');
  await db.collection('limits').get().then((all) => Promise.all(all.docs.map((row) => row.ref.delete())));
  assert.equal((await as('cat', 'verifyApply', ask)).status, 'open');
  assert.equal((await verify.decide(db, 'cat', 'refuse', '', 'boss', live))[0], 400);
  assert.equal(await verify.decide(db, 'cat', 'refuse', 'Brak kodu', 'boss', live), 'verifyno');
  const no = await as('cat', 'verification');
  assert.deepEqual([no.plus, no.status, no.note, (await person('cat')).verified], [true, 'refused', 'Brak kodu', undefined]);
  assert.equal(photos.size, 0); // gone with the decision
  photos.add('cat');
  await no1({}, 'wait');
  await db.doc('verifications/cat').update({ decided: Timestamp.fromMillis(Date.now() - 31 * day) });
  await as('cat', 'verifyApply', ask);
  await db.doc('users/cat').update({ name: 'Famous' });
  assert.equal((await verify.decide(db, 'cat', 'approve', '', 'boss', live))[0], 409);
  assert.equal(await verify.decide(db, 'cat', 'approve', '', 'boss', live), 'verified');
  assert.equal((await person('cat')).verified, 'yes');

  // It ends with the subscription and returns with it, unless the name has changed.
  await db.doc('verifications/cat').update({ until: Timestamp.fromMillis(1) });
  await verify.sweep(db, notify);
  assert.deepEqual([(await person('cat')).verified, notices], [undefined, [['cat', 'verifyend']]]);
  await as('cat', 'verifyPay', { receipt: good });
  assert.equal((await person('cat')).verified, 'yes');
  await as('cat', 'verifyPay', { receipt: shop.sign(sale({ revocationDate: Date.now() })) });
  assert.equal((await person('cat')).verified, undefined);
  await db.doc('users/cat').update({ name: 'Other' });
  await as('cat', 'verifyPay', { receipt: good });
  assert.deepEqual([(await person('cat')).verified, (await as('cat', 'verification')).status], [undefined, 'open']);

  // Given by hand it needs no payment; taken away it does not return with one.
  await verify.give(db, 'dan', true, 'boss');
  assert.equal((await person('dan')).verified, 'yes');
  await verify.give(db, 'dan', false, 'boss');
  await as('dan', 'verifyPay', { receipt: shop.sign(sale({ originalTransactionId: '200' })) });
  assert.equal((await person('dan')).verified, undefined);
  await db.doc('admins/dan').set({ role: 'admin' });
  await verify.born(db, 'dan');
  assert.equal((await verify.give(db, 'dan', false, 'boss'))[0], 400);
  assert.equal((await person('dan')).verified, 'official');
  await verify.gone(db, 'cat', live);
  assert.equal((await db.doc('receipts/100').get()).exists, false);
}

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
  assert.ok(sent[0].text.includes('https://whostrendy.com/link?mode=resetPassword&oobCode=1'));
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
  await badges(refused);
  mail.use(null);
  assert.deepEqual(await call(null, { action: 'reset', email: 'ann@example.com' }, from('PL')), { sent: false, on: false });
  console.log('account passed');
})().catch((error) => { console.error(error); process.exit(1); });
