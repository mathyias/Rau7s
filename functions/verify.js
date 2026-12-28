// Trendy+ and the badge of a verified account, which is one of the things Trendy+ gives. Trendy+ itself works from the
// moment it is bought. For the badge somebody of ours first looks whether the account is really theirs; a refusal takes
// nothing else away. The badge is users/{uid}.verified, which nobody but the server writes:
//   'official'   our own account (an administrator's), 'yes'   checked by us
//   verifications/{uid} = { status, proof, name, handle, kind, link, about, note, until, given }   seen by the server only
//     status   new | open (waits for us) | approved | refused      until   Trendy+ is paid for up to then
//     given    an administrator gave the badge, whoever pays
//   receipts/{purchase} = { uid }   one purchase serves one account
//   config/verification = { open, paid }     whether it can be asked for, and whether that takes Trendy+
const { X509Certificate, verify: check, randomInt } = require('crypto');
const { FieldValue, Timestamp } = require('firebase-admin/firestore');

const BUNDLE = 'pl.rauls', PRODUCTS = ['pl.rauls.plus.month'];
// Apple Root CA - G3, which signs every receipt of the App Store.
const APPLE = '63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:A8:C4:88:C3:65:3E:91:79';
// A renewal is told by the app when it is next opened, so the badge does not go on the very day.
const GRACE = 7 * 86400000;
const KINDS = { person: 'Osoba', creator: 'Twórca', brand: 'Marka lub firma' };
const LETTERS = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

const marks = { leaf: '1.2.840.113635.100.6.11.1', middle: '1.2.840.113635.100.6.2.1' };
function oid(text) {
  const [a, b, ...rest] = text.split('.').map(Number), bytes = [a * 40 + b];
  for (const n of rest) {
    const part = [n & 127];
    for (let left = n >>> 7; left; left >>>= 7) part.unshift((left & 127) | 128);
    bytes.push(...part);
  }
  return Buffer.from([6, bytes.length, ...bytes]);
}

/** What the App Store signed, or null when it did not. */
function receipt(jws, root = APPLE) {
  try {
    const [head, body, signature, more] = String(jws).split('.');
    if (!signature || more !== undefined) return null;
    const { alg, x5c } = JSON.parse(Buffer.from(head, 'base64url'));
    if (alg !== 'ES256' || x5c?.length !== 3) return null;
    const [leaf, middle, top] = x5c.map((raw) => new X509Certificate(Buffer.from(raw, 'base64')));
    if (top.fingerprint256 !== root || !middle.checkIssued(top) || !middle.verify(top.publicKey)
      || !leaf.checkIssued(middle) || !leaf.verify(middle.publicKey) || !middle.ca) return null;
    if (!leaf.raw.includes(oid(marks.leaf)) || !middle.raw.includes(oid(marks.middle))) return null;
    if (!check('sha256', Buffer.from(`${head}.${body}`), { key: leaf.publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(signature, 'base64url'))) return null;
    const said = JSON.parse(Buffer.from(body, 'base64url'));
    const signed = Number(said.signedDate);
    for (const one of [leaf, middle, top]) if (!(signed >= Date.parse(one.validFrom) && signed <= Date.parse(one.validTo))) return null;
    return said;
  } catch { return null; }
}

async function settings(db) {
  const now = (await db.doc('config/verification').get()).data() ?? {};
  return { open: now.open === true, paid: now.paid !== false };
}
async function set(db, body, uid) {
  if (typeof body.open !== 'boolean' || typeof body.paid !== 'boolean') return [400, { error: 'Brak ustawienia.' }];
  await db.doc('config/verification').set({ open: body.open, paid: body.paid, by: uid, at: FieldValue.serverTimestamp() });
  return settings(db);
}

const one = (db, uid) => db.doc(`verifications/${uid}`);
async function record(db, uid) {
  const ref = one(db, uid), found = await ref.get();
  if (found.exists) return found.data();
  const proof = 'TRENDY-' + Array.from({ length: 6 }, () => LETTERS[randomInt(LETTERS.length)]).join('');
  // Two calls at once keep the first.
  await ref.create({ status: 'new', proof }).catch(() => {});
  return (await ref.get()).data();
}
const same = (record, person) => record.name === person.get('name') && record.handle === person.get('handle');

/** The badge, or nothing. An account of ours keeps its own. */
async function badge(db, uid, on) {
  const person = db.doc(`users/${uid}`), now = await person.get();
  if (!now.exists || now.get('verified') === 'official') return false;
  await person.update({ verified: on ? 'yes' : FieldValue.delete() });
  return true;
}

const plus = (r) => (r.until?.toMillis?.() ?? 0) > Date.now();
const show = (r, s) => ({ ...s, status: r.status, proof: r.proof, note: r.note ?? null, plus: plus(r), badge: r.status === 'approved' && (r.given === true || !s.paid || plus(r)) });

async function state(db, uid) { return show(await record(db, uid), await settings(db)); }

const line = (value, most) => (typeof value === 'string' ? value.replace(/\s+/g, ' ').trim().slice(0, most) : '');

/** Returns the new state, or the reason why not. */
async function apply(db, uid, body) {
  const now = await settings(db), person = await db.doc(`users/${uid}`).get();
  if (!now.open || !person.exists) return 'closed';
  const link = line(body.link, 300), about = line(body.about, 500);
  if (!Object.hasOwn(KINDS, body.kind ?? '') || about.length < 3) return 'form';
  try { if (!/^https?:$/.test(new URL(link).protocol) || !new URL(link).hostname.includes('.')) return 'link'; } catch { return 'link'; }
  if (now.paid && !plus(await record(db, uid))) return 'plus';
  await record(db, uid);
  await db.runTransaction(async (t) => {
    const status = (await t.get(one(db, uid))).get('status');
    if (['open', 'approved'].includes(status)) return;
    t.update(one(db, uid), { status: 'open', kind: body.kind, link, about, note: null, asked: FieldValue.serverTimestamp(),
      name: person.get('name'), handle: person.get('handle') });
  });
  return state(db, uid);
}

/** A purchase of Trendy+, as the app got it from the App Store. Sent again each time the app opens. */
async function pay(db, uid, jws, root) {
  const bought = receipt(jws, root);
  if (!bought || bought.bundleId !== BUNDLE || !PRODUCTS.includes(bought.productId) || !/^\d{1,40}$/.test(bought.originalTransactionId ?? '')) return 'receipt';
  const claim = db.doc(`receipts/${bought.originalTransactionId}`);
  const owner = await db.runTransaction(async (t) => {
    const now = await t.get(claim);
    if (!now.exists) t.set(claim, { uid, at: FieldValue.serverTimestamp() });
    return now.exists ? now.get('uid') : uid;
  });
  if (owner !== uid) return 'other';
  const r = await record(db, uid), before = r.until?.toMillis?.() ?? 0;
  const until = bought.revocationDate ? 0 : Number(bought.expiresDate) + GRACE;
  // An older receipt does not shorten what is paid for; money given back does.
  if (!(until > before) && !(bought.revocationDate && before)) return state(db, uid);
  await one(db, uid).update({ until: until ? Timestamp.fromMillis(until) : null });
  await settle(db, uid);
  return state(db, uid);
}

/** Puts the badge where the record says it belongs. */
async function settle(db, uid) {
  const r = await record(db, uid), person = await db.doc(`users/${uid}`).get();
  const on = show(r, await settings(db)).badge;
  if (!person.exists || on === (person.get('verified') === 'yes')) return on;
  // Another name since we looked: it is looked at again before the badge stands beside it.
  if (on && !same(r, person)) {
    await one(db, uid).update({ status: 'open', given: false, name: person.get('name'), handle: person.get('handle'), asked: FieldValue.serverTimestamp() });
    return false;
  }
  await badge(db, uid, on);
  return on;
}

/** Decided in the back office. Returns the kind of notice for the person, or an error for the panel. */
async function decide(db, uid, action, note, who) {
  const r = (await one(db, uid).get()).data(), person = await db.doc(`users/${uid}`).get();
  if (!r || r.status !== 'open') return [400, { error: 'Ta prośba nie czeka już na decyzję.' }];
  if (!person.exists) return [404, { error: 'Nie ma takiej osoby.' }];
  const by = { by: who, decided: FieldValue.serverTimestamp() };
  if (action === 'refuse') {
    const why = line(note, 300);
    if (!why) return [400, { error: 'Napisz, dlaczego odmawiasz. Ta osoba to zobaczy.' }];
    await one(db, uid).update({ status: 'refused', note: why, ...by });
    return 'verifyno';
  }
  if (action !== 'approve') return [400, { error: 'Nieznana akcja.' }];
  if (!same(r, person)) {
    await one(db, uid).update({ name: person.get('name'), handle: person.get('handle') });
    return [409, { error: 'Ta osoba zmieniła w międzyczasie nazwę lub nick. Odśwież i sprawdź jeszcze raz.' }];
  }
  await one(db, uid).update({ status: 'approved', note: null, ...by });
  return await settle(db, uid) ? 'verified' : 'verifyend';
}

/** Given or taken away by an administrator, without asking and without Trendy+. */
async function give(db, uid, on, who) {
  const person = await db.doc(`users/${uid}`).get();
  if (!person.exists || person.get('verified') === 'official') return [400, { error: 'To konto Trendy albo nie ma takiej osoby.' }];
  await record(db, uid);
  // Taken away, it does not come back with the next payment: only when asked for and checked again.
  await one(db, uid).update({ status: on ? 'approved' : 'refused', given: on, note: null, name: person.get('name'), handle: person.get('handle'),
    by: who, decided: FieldValue.serverTimestamp() });
  await settle(db, uid);
  return { ok: true };
}

/** Trendy+ that nobody paid for any longer. */
async function sweep(db, notify) {
  const over = await db.collection('verifications').where('until', '<=', Timestamp.now()).limit(20).get();
  for (const row of over.docs) {
    await row.ref.update({ until: null });
    if ((await db.doc(`users/${row.id}`).get()).get('verified') !== 'yes' || await settle(db, row.id)) continue;
    await notify(row.id, `verifyend_${Date.now()}`, { type: 'verifyend', text: '' }, (t) => ({ title: t('verifyend'), body: t('verifyendBody') }));
  }
}

/** The account is gone. */
async function gone(db, uid) {
  await one(db, uid).delete();
  for (const row of (await db.collection('receipts').where('uid', '==', uid).get()).docs) await row.ref.delete();
}

/** Our own account has the badge from the first moment. */
async function born(db, uid) {
  if ((await db.doc(`admins/${uid}`).get()).get('role') === 'admin') await db.doc(`users/${uid}`).update({ verified: 'official' });
}

module.exports = { settings, set, state, apply, pay, decide, give, sweep, born, gone, receipt, oid, KINDS };
