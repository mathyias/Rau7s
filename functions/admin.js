// Back office API for whostrendy.com/admin. The page signs in with Firebase Auth and calls /api/* with the ID token.
// Roles live in the Firestore document admins/{uid} = { role: 'admin' | 'support' }, which nobody can write
// from an app or the web (rules deny it); only the Firebase console and this server can.
const { getFirestore, FieldPath, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const { getStorage } = require('firebase-admin/storage');

const { randomUUID } = require('crypto');
const sounds = require('./sounds');
const ads = require('./ads');
const verify = require('./verify');
const live = verify.photo(() => getStorage().bucket());
const passkeys = require('./passkeys');
const mail = require('./mail');
const { hold, letGo } = require('./hold');

const db = getFirestore();

function send(res, status, body) {
  res.status(status).set('Cache-Control', 'no-store').json(body);
}

// A password alone opens nothing here: 'setup' has no passkey yet, 'passkey' has to use it, 'open' has done so today.
const HOURS = 12;
function gate(token, hasKey, now = Date.now()) {
  if (!hasKey) return 'setup';
  return token.passkey === true && now / 1000 - token.auth_time < HOURS * 3600 ? 'open' : 'passkey';
}
exports.gate = gate;

async function roleOf(req) {
  const header = req.get('Authorization') ?? '';
  if (!header.startsWith('Bearer ')) return null;
  let token;
  // Asks the server too, so that a blocked or signed out account is out at once.
  try { token = await getAuth().verifyIdToken(header.slice(7), true); } catch { return null; }
  const role = (await db.doc(`admins/${token.uid}`).get()).get('role');
  if (role !== 'admin' && role !== 'support') return null;
  return { uid: token.uid, email: token.email ?? '', role, gate: gate(token, await passkeys.has(db, token.uid)) };
}

const waits = (status) => status === 'open' || status === 'held';
const iso = (ts) => (ts?.toDate ? ts.toDate().toISOString() : null);

async function profile(uid) {
  const snap = await db.doc(`users/${uid}`).get();
  return snap.exists ? { uid, handle: snap.get('handle') ?? '', name: snap.get('name') ?? '' } : { uid, handle: '', name: '' };
}

// A small preview of a post so the moderator sees what was reported (no signing permission needed).
async function preview(author, post, folder = 'media') {
  try {
    const [files] = await getStorage().bucket().getFiles({ prefix: `${folder}/${author}/${post}/`, maxResults: 20 });
    const file = files.find((f) => /thumb_/.test(f.name)) ?? files.find((f) => /public_/.test(f.name));
    if (!file || Number(file.metadata.size) > 600000) return null;
    const [data] = await file.download();
    return `data:image/jpeg;base64,${data.toString('base64')}`;
  } catch { return null; }
}

// The film of a post, or null when it is a photo.
async function film(author, post, folder = 'media') {
  const [files] = await getStorage().bucket().getFiles({ prefix: `${folder}/${author}/${post}/`, maxResults: 20 });
  return files.find((f) => /\/film_/.test(f.name)) ?? null;
}

// The sound itself, so that the moderator can hear what was reported.
async function recording(owner, id) {
  try {
    const [data] = await getStorage().bucket().file(sounds.file(owner, id)).download();
    return `data:audio/mp4;base64,${data.toString('base64')}`;
  } catch { return null; }
}

// What was reported: a post or a Drop, and the folder of its files.
async function reported(id) {
  for (const [name, folder] of [['posts', 'media'], ['drops', 'drops']]) {
    const doc = await db.doc(`${name}/${id}`).get();
    if (doc.exists) return { post: doc.data(), folder };
  }
  return { post: undefined, folder: 'media' };
}

async function removePost(author, post) {
  // The files of a Drop go after it (onDropDeleted).
  await db.doc(`drops/${post}`).delete();
  await db.recursiveDelete(db.doc(`posts/${post}`));
  await getStorage().bucket().deleteFiles({ prefix: `media/${author}/${post}/` }).catch(() => {});
}

const DAYS = 30;
const count = async (query) => (await query.count().get()).data().count;

const routes = {
  'GET /me': async (_req, _body, who) => who,

  // Who changed what here.
  'GET /log': async (_req, _body, who) => {
    if (who.role !== 'admin') return { items: [] };
    const rows = await db.collection('adminLog').orderBy('at', 'desc').limit(30).get();
    return { items: rows.docs.map((d) => ({ who: d.get('who'), what: d.get('what'), at: iso(d.get('at')) })) };
  },

  'GET /stats': async () => ({
    users: await count(db.collection('users')),
    posts: await count(db.collection('posts')),
    postsWeek: await count(db.collection('posts').where('published', '>=', Timestamp.fromMillis(Date.now() - 7 * 86400000))),
    // New reports carry no status field yet, so open = all minus the handled ones.
    reportsOpen: (await count(db.collection('reports')))
      - (await count(db.collection('reports').where('status', 'in', ['removed', 'dismissed']))),
    supportOpen: await count(db.collection('support').where('status', '==', 'open')),
    badgesOpen: await count(db.collection('verifications').where('status', '==', 'open')),
  }),

  // Who asks for the badge of a verified account (verify.js).
  'GET /verifications': async () => {
    const rows = await db.collection('verifications').where('status', 'in', ['open', 'approved', 'on', 'refused']).limit(300).get();
    const items = rows.docs.filter((r) => r.get('asked')).sort((a, b) => b.get('asked').toMillis() - a.get('asked').toMillis());
    return { ...(await verify.settings(db)), items: await Promise.all(items.map(async (r) => ({
      id: r.id, status: r.get('status'), user: await profile(r.id), email: (await getAuth().getUser(r.id).catch(() => null))?.email ?? '',
      kind: verify.KINDS[r.get('kind')] ?? '', link: r.get('link'), second: r.get('second') ?? null, about: r.get('about'), proof: r.get('proof'), live: r.get('kind') !== 'brand', note: r.get('note') ?? '',
      asked: iso(r.get('asked')), until: iso(r.get('until')) }))) };
  },

  // The photo with the code, on demand. It is deleted with the decision.
  'GET /verifications/:id/live': async (_req, _body, _who, params) => {
    const data = await live.read(params.id);
    return data ? { image: `data:image/jpeg;base64,${data.toString('base64')}` } : [404, { error: 'Nie ma zdjęcia.' }];
  },

  'POST /verifications/settings': async (_req, body, who) => {
    if (who.role !== 'admin') return [403, { error: 'Weryfikację ustawia tylko administrator.' }];
    return verify.set(db, body, who.uid);
  },

  // action: approve | refuse, the latter with a reason that the person sees
  'POST /verifications/:id': async (_req, body, who, params, { notify }) => {
    const said = await verify.decide(db, params.id, body.action, body.note, who.uid, live);
    if (typeof said !== 'string') return said;
    await notify(params.id, `${said}_${Date.now()}`, { type: said, text: '' }, (t) => ({ title: t(said), body: t(`${said}Body`) }));
    return { ok: true };
  },

  'POST /users/:id/badge': async (_req, body, who, params, { notify }) => {
    if (who.role !== 'admin') return [403, { error: 'Znaczki daje tylko administrator.' }];
    const said = await verify.give(db, params.id, body.on === true, who.uid);
    if (body.on === true && said.ok) await notify(params.id, `verified_${Date.now()}`, { type: 'verified', text: '' }, (t) => ({ title: t('verified'), body: t('verifiedBody') }));
    return said;
  },

  // Whether the songs of Apple play in the app. Turned off here, they go silent for everybody at once.
  'GET /music': async () => ({ apple: (await db.doc('config/music').get()).get('apple') !== false }),

  'POST /music': async (_req, body, who) => {
    if (who.role !== 'admin') return [403, { error: 'Muzykę wyłącza tylko administrator.' }];
    if (typeof body.apple !== 'boolean') return [400, { error: 'Brak ustawienia.' }];
    await db.doc('config/music').set({ apple: body.apple, by: who.uid, at: FieldValue.serverTimestamp() });
    return { apple: body.apple };
  },

  // Advertisements (ads.js). A new one waits until it is turned on.
  'GET /ads': async () => ({ ...(await ads.settings(db)), items: await ads.list(db) }),

  'POST /ads/settings': async (_req, body, who) => {
    if (who.role !== 'admin') return [403, { error: 'Reklamy ustawia tylko administrator.' }];
    return ads.set(db, body, who.uid);
  },

  'POST /ads': async (_req, body, who) => {
    if (who.role !== 'admin') return [403, { error: 'Reklamy dodaje tylko administrator.' }];
    const ad = ads.read(body);
    if (typeof ad === 'string') return [400, { error: ad }];
    const image = ads.picture(body.image);
    if (!image) return [400, { error: 'Dodaj zdjęcie reklamy.' }];
    const id = randomUUID().toUpperCase();
    await getStorage().bucket().file(`ads/${id}.jpg`).save(image, { contentType: 'image/jpeg', resumable: false });
    await db.doc(`ads/${id}`).set({ ...ad, active: false, created: FieldValue.serverTimestamp(), by: who.uid });
    return { id };
  },

  // action: on | off | remove
  'POST /ads/:id': async (_req, body, who, params) => {
    if (who.role !== 'admin') return [403, { error: 'Reklamy zmienia tylko administrator.' }];
    const ref = db.doc(`ads/${params.id}`);
    if (!(await ref.get()).exists) return [404, { error: 'Nie ma takiej reklamy.' }];
    if (body.action === 'remove') {
      await db.recursiveDelete(ref);
      await getStorage().bucket().file(`ads/${ref.id}.jpg`).delete({ ignoreNotFound: true });
    } else if (body.action === 'on' || body.action === 'off') {
      await ref.update({ active: body.action === 'on' });
    } else {
      return [400, { error: 'Nieznana akcja.' }];
    }
    return { ok: true };
  },

  'GET /reports': async () => {
    const snap = await db.collection('reports').orderBy('created', 'desc').limit(100).get();
    const items = [];
    for (const doc of snap.docs) {
      const r = doc.data();
      const status = r.status ?? 'open';
      if (r.sound) {
        const sound = (await db.doc(`sounds/${r.sound}`).get()).data();
        items.push({
          id: doc.id, status, reason: r.reason, created: iso(r.created), due: iso(r.due), sound: true,
          author: await profile(r.author), reporter: await profile(r.reporter),
          caption: sound?.name ?? null, postExists: Boolean(sound), hidden: sound?.hidden === true, uses: sound?.uses ?? 0,
          image: null, audio: waits(status) && sound ? await recording(sound.author, r.sound) : null,
          handledBy: r.handledBy ?? null,
        });
        continue;
      }
      const { post, folder } = await reported(r.post);
      items.push({
        id: doc.id, status, reason: r.reason, created: iso(r.created), due: iso(r.due), postId: r.post,
        author: await profile(r.author), reporter: await profile(r.reporter),
        caption: post?.caption ?? null, postExists: Boolean(post),
        image: waits(status) && post ? await preview(r.author, r.post, folder) : null,
        film: waits(status) && post ? Boolean(await film(r.author, r.post, folder).catch(() => null)) : false,
        handledBy: r.handledBy ?? null,
      });
    }
    return { items };
  },

  // The film is heavy, so it is sent only when the moderator asks for it.
  'GET /reports/:id/film': async (_req, _body, _who, params) => {
    const report = (await db.doc(`reports/${params.id}`).get()).data();
    const file = report?.post ? await film(report.author, report.post, (await reported(report.post)).folder) : null;
    if (!file) return [404, { error: 'Nie ma tego filmu.' }];
    const [data] = await file.download();
    return { film: `data:video/mp4;base64,${data.toString('base64')}` };
  },

  // action: hold (hidden for up to 30 days while a hard case is looked into) | dismiss (support or admin) | remove (admin only: deletes the post and its photo files)
  'POST /reports/:id': async (_req, body, who, params, { notify }) => {
    const ref = db.doc(`reports/${params.id}`);
    const say = (uid, type, fields = {}) => uid && notify(uid, `${type}_${params.id}`, { type, text: '', ...fields }, (t) => ({ title: t(type), body: t(`${type}Body`) }))
      .catch((error) => console.error('not told', type, error.message));
    const report = (await ref.get()).data();
    if (!report) return [404, { error: 'Nie ma takiego zgłoszenia.' }];
    if (body.action === 'remove') {
      if (who.role !== 'admin') return [403, { error: 'Usuwać posty może tylko administrator.' }];
      // The file of a sound goes after its document (onSoundDelete).
      if (report.sound) await db.doc(`sounds/${report.sound}`).delete();
      else await removePost(report.author, report.post);
      await ref.update({ status: 'removed', handledBy: who.email, handled: FieldValue.serverTimestamp() });
      if (!report.sound) await say(report.author, 'removed');
      await say(report.reporter, 'reportdone');
    } else if (body.action === 'dismiss') {
      if (report.sound) {
        const sound = db.doc(`sounds/${report.sound}`);
        if ((await sound.get()).exists) await sound.update({ hidden: false });
      }
      const back = report.post ? await letGo(db, report.post, params.id) : null;
      await ref.update({ status: 'dismissed', handledBy: who.email, handled: FieldValue.serverTimestamp() });
      if (back) await say(back, 'restored', { post: report.post });
      await say(report.reporter, 'reportdone');
    } else if (body.action === 'hold') {
      const due = Timestamp.fromMillis((report.created?.toMillis() ?? Date.now()) + DAYS * 86400000);
      if (report.sound) await db.doc(`sounds/${report.sound}`).update({ hidden: true });
      const author = report.post ? await hold(db, report.post) : null;
      if (report.post && !author) return [404, { error: 'Post już nie istnieje.' }];
      await ref.update({ status: 'held', due, handledBy: who.email, handled: FieldValue.serverTimestamp() });
      if (author) await say(author, 'held', { post: report.post });
      await say(report.reporter, 'reportheld');
    } else {
      return [400, { error: 'Nieznana akcja.' }];
    }
    return { ok: true };
  },

  'GET /support': async () => {
    const snap = await db.collection('support').orderBy('created', 'desc').limit(100).get();
    const items = [];
    for (const doc of snap.docs) {
      const t = doc.data();
      let email = t.email ?? '';
      if (t.uid) try { email = (await getAuth().getUser(t.uid)).email ?? ''; } catch { /* account may be gone */ }
      items.push({
        id: doc.id, status: t.status ?? 'open', subject: t.subject, message: t.message, created: iso(t.created),
        user: t.uid ? await profile(t.uid) : null, email, replies: (t.replies ?? []).map((r) => ({ text: r.text, by: r.by, at: iso(r.at) })), note: t.note ?? '', handledBy: t.handledBy ?? null,
      });
    }
    return { items, mail: mail.on() };
  },

  // An answer in the look of our mail, with the code of the account.
  'POST /support/:id/reply': async (_req, body, who, params) => {
    const ref = db.doc(`support/${params.id}`), t = (await ref.get()).data();
    const answer = String(body.reply ?? '').trim().slice(0, 5000);
    if (!t) return [404, { error: 'Nie ma takiego zgłoszenia.' }];
    if (!answer) return [400, { error: 'Napisz odpowiedź.' }];
    if (!mail.on()) return [400, { error: 'Poczta nie jest jeszcze podłączona.' }];
    const account = t.uid ? await getAuth().getUser(t.uid).catch(() => null) : null;
    const to = account?.email ?? t.email;
    if (!to) return [400, { error: 'Ta osoba nie ma adresu e-mail.' }];
    const mine = account ? await mail.codeOf(db, account.uid) : { lang: t.lang || 'en' };
    const title = (mail.WORDS[mine.lang] ?? mail.WORDS.en).reply[0];
    await mail.send(to, mail.compose(mine.lang, { title, body: answer, quote: t.message, code: mine.code }));
    await ref.update({ status: 'done', replies: FieldValue.arrayUnion({ text: answer, by: who.email, at: Timestamp.now() }), handledBy: who.email, handled: FieldValue.serverTimestamp() });
    return { ok: true };
  },

  'POST /support/:id': async (_req, body, who, params) => {
    const ref = db.doc(`support/${params.id}`);
    if (!(await ref.get()).exists) return [404, { error: 'Nie ma takiego zgłoszenia.' }];
    const status = body.status === 'done' ? 'done' : 'open';
    await ref.update({
      status, note: String(body.note ?? '').slice(0, 2000), handledBy: who.email, handled: FieldValue.serverTimestamp(),
    });
    return { ok: true };
  },

  'GET /users': async (req) => {
    const handle = String(req.query.q ?? '').trim().replace(/^@/, '').toLowerCase();
    if (!handle) return { items: [] };
    const found = await db.collection('handles').orderBy(FieldPath.documentId())
      .startAt(handle).endAt(handle + '\uf8ff').limit(12).get();
    return {
      items: await Promise.all(found.docs.map(async (entry) => {
        const uid = entry.get('uid');
        const auth = await getAuth().getUser(uid).catch(() => null);
        return {
          ...(await profile(uid)), badge: (await db.doc(`users/${uid}`).get()).get('verified') ?? null, email: auth?.email ?? '', disabled: auth?.disabled ?? false,
          created: auth?.metadata?.creationTime ?? null,
          posts: await count(db.collection('posts').where('author', '==', uid)),
          reportsAgainst: await count(db.collection('reports').where('author', '==', uid)),
        };
      })),
    };
  },

  // A new sign for our mail, when somebody asks support because theirs has got known.
  'POST /users/:id/sign': async (_req, _body, _who, params, { notify }) => {
    if (!(await db.doc(`users/${params.id}`).get()).exists) return [404, { error: 'Nie ma takiej osoby.' }];
    await mail.codeOf(db, params.id, { renew: true });
    await notify(params.id, `sign_${Date.now()}`, { type: 'sign', text: '' }, (t) => ({ title: t('sign'), body: t('signBody') }));
    return { ok: true };
  },

  // Blocks or unblocks signing in (admin only). The person keeps their data.
  'POST /users/:uid': async (_req, body, who, params) => {
    if (who.role !== 'admin') return [403, { error: 'Konta blokuje tylko administrator.' }];
    if (params.uid === who.uid) return [400, { error: 'Nie można zablokować własnego konta.' }];
    await getAuth().updateUser(params.uid, { disabled: Boolean(body.disabled) });
    return { ok: true };
  },
};

function match(method, path) {
  for (const [key, handler] of Object.entries(routes)) {
    const [m, pattern] = key.split(' ');
    if (m !== method) continue;
    const names = [];
    const regex = new RegExp(`^${pattern.replace(/:(\w+)/g, (_, n) => { names.push(n); return '([^/]+)'; })}$`);
    const found = path.match(regex);
    if (found) return { handler, params: Object.fromEntries(names.map((n, i) => [n, decodeURIComponent(found[i + 1])])) };
  }
  return null;
}

exports.handle = async (req, res, tools = {}) => {
  const who = await roleOf(req);
  if (!who) return send(res, 401, { error: 'Zaloguj się kontem z uprawnieniami.' });
  const path = req.path.replace(/^\/api/, '').replace(/\/$/, '') || '/';
  const found = match(req.method, path);
  if (!found) return send(res, 404, { error: 'Nie ma takiej akcji.' });
  if (who.gate !== 'open' && path !== '/me') return send(res, 403, { error: 'Zaloguj się kluczem dostępu.' });
  try {
    const result = await found.handler(req, req.body ?? {}, who, found.params, tools);
    if (req.method !== 'GET' && !Array.isArray(result)) {
      const how = ['action', 'status', 'disabled', 'apple'].filter((k) => k in (req.body ?? {})).map((k) => `${k}: ${String(req.body[k]).slice(0, 20)}`);
      await db.collection('adminLog').add({ who: who.email || who.uid, what: [path, ...how].join(' · '), at: FieldValue.serverTimestamp() });
    }
    return Array.isArray(result) ? send(res, result[0], result[1]) : send(res, 200, result);
  } catch (error) {
    console.error(error);
    return send(res, 500, { error: 'Błąd serwera. Spróbuj ponownie.' });
  }
};
