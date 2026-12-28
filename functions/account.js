// What an account asks the server for: its sign for mail, a new password, word of a sign-in on another device; and the
// contact form of the site, which needs no account.
const { createHash } = require('crypto');
const { FieldValue } = require('firebase-admin/firestore');
const { HttpsError } = require('firebase-functions/v2/https');
const mail = require('./mail');
const { allow } = require('./limits');
const verify = require('./verify');

const fail = (code, message) => { throw new HttpsError(code, message); };
const line = (value, most) => (typeof value === 'string' ? value.replace(/\s+/g, ' ').trim().slice(0, most) : '');
const address = (value) => (typeof value === 'string' && value.length <= 254 && /^[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]+$/.test(value.trim()) ? value.trim() : null);
const TOPICS = { account: 'Konto', report: 'Zgłoszenie treści', rights: 'Prawa autorskie', privacy: 'Dane osobowe', other: 'Inna sprawa' };

const deviceId = (device) => createHash('sha256').update(device).digest('hex').slice(0, 40);

/** Whence a request comes. Hosting says the country; it is a guess from the network, not where somebody stands. */
function origin(raw) {
  const ip = String(raw?.get?.('fastly-client-ip') || raw?.get?.('x-forwarded-for') || raw?.ip || '').split(',')[0].trim();
  const country = String(raw?.get?.('x-country-code') || raw?.get?.('x-appengine-country') || '').toUpperCase();
  return { ip: ip || 'unknown', country: /^[A-Z]{2}$/.test(country) && country !== 'ZZ' ? country : null };
}
const countryName = (code, lang, unknown) => (code ? new Intl.DisplayNames([lang], { type: 'region' }).of(code) : unknown);

// The page that takes the link is on our own domain as well, which is what somebody looks at before tapping it.
// Opens web/link.html. Firebase always writes English into the link; without it the page follows the phone.
const ours = (link) => {
  const { searchParams } = new URL(link);
  searchParams.delete('lang');
  return `https://whostrendy.com/link?${searchParams}`;
};

function make({ db, auth, notify, root, live }) {
  const actions = {
    // The sign cannot be changed here: only the back office does it, when somebody asks (admin.js).
    code: async (me, body) => {
      const { code } = await mail.codeOf(db, me.uid, { lang: line(body.lang, 8) });
      return { code, on: mail.on() };
    },

    // Said by the app after somebody has signed in. A device not seen before is told to the owner everywhere else.
    signedIn: async (me, body, raw) => {
      const device = line(body.device, 100);
      if (!device) fail('invalid-argument', 'No device.');
      if (!await allow(db, 'signedIn', me.uid, 30, 60)) return { ok: true };
      const { country } = origin(raw);
      const logins = db.collection(`users/${me.uid}/logins`);
      const ref = logins.doc(deviceId(device)), settings = db.doc(`users/${me.uid}/settings/mail`);
      const [old, before] = await Promise.all([ref.get(), settings.get()]);
      const model = line(body.model, 40) || 'iPhone', system = line(body.system, 40);
      await ref.set({ model, system, country, last: FieldValue.serverTimestamp(), ...(old.exists ? {} : { first: FieldValue.serverTimestamp() }) }, { merge: true });
      await mail.codeOf(db, me.uid, { lang: line(body.lang, 8) });
      // The first one ever is the person themselves, making the account.
      if (!before.get('known')) await settings.set({ known: true }, { merge: true });
      if (old.exists || !before.get('known')) return { ok: true };
      const zone = line(body.zone, 60);
      await Promise.all([
        notify(me.uid, `login_${ref.id}`, { type: 'login', text: [model, country].filter(Boolean).join(' · ') }, (t) => ({ title: t('login'), body: t('loginBody') }), body.token),
        mail.tell(db, me.uid, me.token.email, 'login', { facts: (w, lang) => [[w.device, [model, system].filter(Boolean).join(', ')],
          [w.place, countryName(country, lang, w.unknown)], [w.time, time(lang, zone)]] }),
      ]);
      return { ok: true };
    },

    // Goes with signing the other devices out: whoever comes back from one of them is new again.
    forgetOthers: async (me, body) => {
      const kept = deviceId(line(body.device, 100));
      for (const row of (await db.collection(`users/${me.uid}/logins`).get()).docs) if (row.id !== kept) await row.ref.delete();
      return { ok: true };
    },

    logins: async (me) => ({
      items: (await db.collection(`users/${me.uid}/logins`).orderBy('last', 'desc').limit(20).get()).docs.map((row) => ({
        id: row.id, model: row.get('model'), system: row.get('system') ?? '', country: row.get('country') ?? null, last: row.get('last').toMillis() })),
    }),

    // The answer is the same whether there is such an account or not.
    reset: async (_me, body, raw) => {
      const to = address(body.email);
      if (!to) fail('invalid-argument', 'No address.');
      if (!mail.on()) return { sent: false, on: false };
      if (!await allow(db, 'reset-from', origin(raw).ip, 10, 60) || !await allow(db, 'reset', to.toLowerCase(), 3, 60)) return { sent: true };
      const user = await auth.getUserByEmail(to).catch(() => null);
      if (!user || user.disabled) return { sent: true };
      const link = ours(await auth.generatePasswordResetLink(user.email));
      if (!await mail.tell(db, user.uid, user.email, 'reset', { link })) return { sent: false, on: true };
      return { sent: true };
    },

    // Only right after the password has been typed again.
    changeEmail: async (me, body) => {
      const to = address(body.email);
      if (!to || !me.token.email) fail('invalid-argument', 'No address.');
      if (Date.now() / 1000 - me.token.auth_time > 300) fail('failed-precondition', 'Sign in again.');
      if (!mail.on()) return { sent: false, on: false };
      if (!await allow(db, 'change', me.uid, 5, 60)) fail('resource-exhausted', 'Too many.');
      const link = ours(await auth.generateVerifyAndChangeEmailLink(me.token.email, to));
      // Without the code: nobody has shown yet that this address is theirs.
      return { sent: await mail.tell(db, me.uid, to, 'change', { link, code: null }), on: true };
    },

    // The badge of a verified account (verify.js).
    verification: (me) => verify.state(db, me.uid, { auth }),
    verifyApply: async (me, body) => {
      if (!await allow(db, 'verify', me.uid, 5, 1440)) fail('resource-exhausted', 'Too many.');
      const said = await verify.apply(db, me.uid, body, { auth, live });
      if (typeof said === 'string') fail('failed-precondition', said);
      return said;
    },
    verifyPay: async (me, body) => {
      if (!await allow(db, 'verifyPay', me.uid, 60, 60)) fail('resource-exhausted', 'Too many.');
      const said = await verify.pay(db, me.uid, body.receipt, root, { auth });
      if (typeof said === 'string') fail('failed-precondition', said);
      return said;
    },

    // Where a request seems to come from, as a sign-in would show it.
    where: async (_me, _body, raw) => ({ country: origin(raw).country }),

    // The form on whostrendy.com/support.
    contact: async (me, body, raw) => {
      // A field nobody sees; what fills it in is a machine.
      if (body.website) return { ok: true };
      const email = address(body.email), message = typeof body.message === 'string' ? body.message.trim() : '';
      const topic = Object.hasOwn(TOPICS, body.topic ?? '') ? TOPICS[body.topic] : TOPICS.other;
      if (!email || message.length < 5 || message.length > 3000) fail('invalid-argument', 'Check the form.');
      if (!await allow(db, 'contact', origin(raw).ip, 5, 60) || !await allow(db, 'contact-all', 'all', 300, 60)) fail('resource-exhausted', 'Too many.');
      await db.collection('support').add({ uid: null, web: true, email, subject: topic, message, lang: line(body.lang, 8),
        status: 'open', created: FieldValue.serverTimestamp() });
      return { ok: true };
    },
  };
  const open = new Set(['reset', 'contact', 'where']);

  return async (me, body, raw) => {
    const action = Object.hasOwn(actions, body?.action ?? '') ? actions[body.action] : null;
    if (!action) fail('invalid-argument', 'Unknown action.');
    if (!me && !open.has(body.action)) fail('unauthenticated', 'Sign in first.');
    return action(me ? { uid: me.uid, token: me.token ?? {} } : null, body, raw);
  };
}

function time(lang, zone, now = new Date()) {
  const write = (timeZone) => new Intl.DateTimeFormat(lang, { dateStyle: 'long', timeStyle: 'short', timeZone }).format(now);
  try { return zone ? `${write(zone)} (${zone})` : `${write('UTC')} (UTC)`; } catch { return `${write('UTC')} (UTC)`; }
}

module.exports = { make, origin };
