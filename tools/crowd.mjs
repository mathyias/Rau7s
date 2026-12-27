// Fills the project with a hundred demo accounts (demo: true, uid "demo-…"), their posts, trends, talk and Drops, and
// ties some of them to one account of the owner. node crowd.mjs plan|cut|fill|ties|news|drops|wipe
import { createHash, randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { always, answers, back, bios, dares, films, mark, people, themes } from './crowd-data.mjs';

const require = createRequire(import.meta.url);
const stage = process.argv[2];
const wait = (seconds) => new Promise((done) => setTimeout(done, seconds * 1000));
const uidOf = (handle) => `demo-${handle}`;
const newId = () => randomUUID().toUpperCase();
// Always the same choices, so that a step can be run again.
let state = 20261227;
const chance = () => { state = (state * 1664525 + 1013904223) >>> 0; return state / 2 ** 32; };
const whole = (from, to) => from + Math.floor(chance() * (to - from + 1));
const mix = (list) => list.map((x) => [chance(), x]).sort((a, b) => a[0] - b[0]).map((x) => x[1]);
const photos = JSON.parse(readFileSync(new URL('./crowd-photos.json', import.meta.url), 'utf8')); // theme: [clip]
const still = (id) => `https://assets.mixkit.co/videos/${id}/${id}-thumb-720-0.jpg`;
const songs = JSON.parse(readFileSync('RAU7S/Music/songs.json', 'utf8'));

// What everybody posts.
function plan() {
  const rest = Object.fromEntries(Object.keys(themes).map((t) => [t, mix(photos[t]).map((id) => ({ key: `p${id}`, url: still(id) }))]));
  const clips = mix(films);
  const words = Object.fromEntries(Object.entries(themes).map(([t, v]) => [t, mix(v.says)]));
  const turn = {};
  const say = (t) => words[t][(turn[t] = (turn[t] ?? -1) + 1) % words[t].length];
  const writers = people.filter((p) => p.kind !== 'q');
  const posts = [], drops = [];
  const add = (p, extra = {}) => {
    const film = extra.film ?? null;
    const media = film ?? rest[p.theme].pop();
    if (!media) return null;
    const hours = extra.hours ?? (chance() < 0.4 ? 1 + chance() * 40 : 40 + chance() * 440);
    const post = { by: p.handle, theme: film?.theme ?? p.theme, media, film: !!film, hours, private: p.kind === 'p',
      caption: extra.caption ?? mark(say(film?.theme ?? p.theme), chance() < 0.55 ? themes[p.theme].tags[whole(0, themes[p.theme].tags.length - 1)] : '') };
    if (chance() < (film ? 0.7 : 0.2)) post.song = songs[whole(0, songs.length - 1)].id;
    if (extra.to) post.to = extra.to;
    posts.push(post);
    return post;
  };
  for (const p of writers) add(p, { hours: 60 + chance() * 500 }); // the first one is also the profile picture
  // Trends: somebody dares, others answer.
  for (const t of mix(Object.keys(themes))) {
    const [first, ...others] = mix(writers.filter((p) => p.theme === t && p.kind !== 'p'));
    if (!first) continue;
    const hours = 20 + chance() * 160;
    const root = add(first, { hours, caption: mark(dares[t], themes[t].tags[0]) });
    if (!root) continue;
    const guests = mix(writers.filter((p) => p.theme !== t && p.kind !== 'p')).slice(0, whole(0, 3));
    for (const p of [...others, ...guests]) {
      const media = clips.findIndex((c) => c.theme === t);
      const film = media >= 0 && chance() < 0.5 ? clips.splice(media, 1)[0] : null;
      const mine = guests.includes(p) ? { ...p, theme: t } : p;
      add(mine, { to: root, hours: hours * (0.05 + chance() * 0.85), film, caption: chance() < 0.7 ? answers[whole(0, answers.length - 1)] : say(t) });
    }
  }
  // Films and further photos of their own; some people post a lot, some hardly ever.
  for (const film of clips.splice(0, 10)) { const own = mix(writers.filter((p) => p.theme === film.theme)); add(own[0] ?? writers[whole(0, 60)], { film }); }
  for (const p of mix(writers).slice(0, 45)) for (let n = whole(1, 3); n > 0; n--) add(p);
  // Drops.
  for (const p of mix(writers).slice(0, 42)) for (let n = whole(1, 3); n > 0; n--) {
    const film = clips.length && chance() < 0.35 ? clips.pop() : null;
    const media = film ?? rest[p.theme].pop();
    if (media) drops.push({ by: p.handle, media, film: !!film, theme: film?.theme ?? p.theme, friends: p.kind === 'p' || chance() < 0.25, hours: 0.2 + chance() * 21,
      caption: chance() < 0.7 ? say(film?.theme ?? p.theme) : '', song: chance() < 0.25 ? songs[whole(0, songs.length - 1)].id : undefined });
  }
  return { posts, drops };
}
const made = plan();
if (stage === 'plan') {
  const c = {}; for (const p of made.posts) c[p.to ? 'answers' : p.film ? 'films' : 'photos'] = (c[p.to ? 'answers' : p.film ? 'films' : 'photos'] ?? 0) + 1;
  console.log(c, 'posts', made.posts.length, 'drops', made.drops.length, 'without a post', people.filter((p) => p.kind !== 'q' && !made.posts.some((x) => x.by === p.handle)).length);
}

const run = (...args) => execFileSync('ffmpeg', ['-v', 'error', '-y', ...args]);
async function fetched(url, file, pause) {
  if (existsSync(file)) return file;
  for (let tries = 0; tries < 6; tries++) {
    await wait(pause);
    const answer = await fetch(url, { headers: { 'User-Agent': 'demo-media-fetch/1.0' }, signal: AbortSignal.timeout(90000) }).catch(() => null);
    if (answer?.ok) { writeFileSync(file, Buffer.from(await answer.arrayBuffer())); return file; }
    if (answer && answer.status !== 429 && answer.status < 500) break;
    await wait(20);
  }
  return null;
}
// The 4:5 the app shows, and a small one; for a film its first frame.
async function cut(item) {
  try { return await made4(item); } catch (error) { console.log(`No file for ${item.media.key}: ${String(error.message).slice(0, 80)}`); return false; }
}
async function made4(item) {
  const m = item.media, out = `media/${m.key}`;
  if (existsSync(`${out}-thumb.jpg`)) return true;
  const source = item.film ? await fetched(`https://assets.mixkit.co/videos/${m.clip}/${m.clip}-720.mp4`, `media/clip${m.clip}.mp4`, 3)
    : await fetched(m.url, `media/${m.key}-raw.jpg`, 0.4);
  if (!source) { console.log(`No file for ${m.key}`); return false; }
  if (item.film) {
    // Some clips are shorter than planned.
    const whole = Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', source]).toString());
    m.at = Math.max(0, Math.min(m.at, whole - m.length - 0.2));
  }
  const frame = `crop='min(iw,ih*0.8)':'min(ih,iw*1.25)':'clip(iw*${m.x ?? 0.5}-ow/2,0,iw-ow)':'(ih-oh)/2',scale=1080:1350:flags=lanczos,setsar=1`;
  run(...(item.film ? ['-ss', `${m.at}`] : []), '-i', source, '-frames:v', '1', '-vf', frame, '-q:v', '3', `${out}.jpg`);
  if (item.film) {
    run('-ss', `${m.at}`, '-t', `${m.length}`, '-i', source, '-vf', `${frame},fps=30,format=yuv420p`, '-an', '-c:v', 'libx264', '-profile:v', 'high',
      '-preset', 'fast', '-crf', '23', '-maxrate', '3500k', '-bufsize', '7000k', '-g', '60', '-movflags', '+faststart', `${out}.mp4`);
    m.seconds = Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', `${out}.mp4`]).toString());
  }
  run('-i', `${out}.jpg`, '-vf', 'scale=576:720:flags=lanczos', '-q:v', '4', `${out}-thumb.jpg`);
  return true;
}
mkdirSync('media', { recursive: true });
if (stage === 'cut') for (const item of [...made.posts, ...made.drops]) await cut(item);
if (['plan', 'cut'].includes(stage)) process.exit(0);

const { initializeApp, cert } = require('firebase-admin/app');
const { FieldValue, Timestamp, getFirestore } = require('firebase-admin/firestore');
const { getStorage } = require('firebase-admin/storage');
const { refreshCommentPreview } = require('./preview.js');
const { refreshLeader } = require('./trends.js');
const project = process.env.FIREBASE_PROJECT_ID;
initializeApp({ credential: cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT)), projectId: project });
const db = getFirestore();
const ago = (hours) => Timestamp.fromMillis(Date.now() - hours * 3600 * 1000);
let store;
for (const name of [`${project}.firebasestorage.app`, `${project}.appspot.com`]) {
  const [there] = await getStorage().bucket(name).exists().catch(() => [false]);
  if (there) { store = getStorage().bucket(name); break; }
}
// Several at a time.
async function each(list, work, wide = 12) {
  const left = [...list.entries()];
  await Promise.all(Array.from({ length: wide }, async () => { while (left.length) { const [n, x] = left.shift(); await work(x, n); } }));
}
// The one account of the owner, known here only by the hash of its handle.
async function owner() {
  const found = (await db.collection('handles').get()).docs.find((d) => createHash('sha256').update(d.id).digest('hex') === process.env.OWNER_HASH);
  if (!found) throw new Error('The account was not found');
  return found.get('uid');
}
const crowd = new Set(people.map((p) => uidOf(p.handle)));
const songOf = (id) => { const s = songs.find((x) => x.id === id); return s && { song: s.id, start: s.start, words: chance() < 0.4 }; };

async function put(item, folder, uid, id, revision) {
  const up = (file, name, contentType) => store.upload(`media/${file}`, { destination: `${folder}/${uid}/${id}/${name}`, metadata: { contentType } });
  await up(`${item.media.key}.jpg`, `public_${revision}.jpg`, 'image/jpeg');
  await up(`${item.media.key}-thumb.jpg`, `thumb_${revision}.jpg`, 'image/jpeg');
  if (item.film) await up(`${item.media.key}.mp4`, `film_${revision}.mp4`, 'video/mp4');
}

async function wipe() {
  const mine = await owner();
  for (const uid of crowd) {
    for (const name of ['posts', 'drops']) for (const d of (await db.collection(name).where('author', '==', uid).get()).docs) await db.recursiveDelete(d.ref);
    for (const d of (await db.collection('threads').where('members', 'array-contains', uid).get()).docs) await db.recursiveDelete(d.ref);
    await store.deleteFiles({ prefix: `media/${uid}/` });
    await store.deleteFiles({ prefix: `drops/${uid}/` });
    await db.recursiveDelete(db.doc(`users/${uid}`));
    const handle = db.doc(`handles/${uid.slice(5)}`);
    if ((await handle.get()).get('uid') === uid) await handle.delete();
    for (const part of ['edges', 'blocks']) await db.doc(`users/${mine}/${part}/${uid}`).delete();
  }
  // What they left on other people's posts, and what the owner was told of them.
  for (const c of (await db.collectionGroup('comments').get()).docs) if (crowd.has(c.get('author'))) { await c.ref.delete(); }
  for (const p of (await db.collection('posts').get()).docs) {
    const out = (p.get('likedBy') ?? []).filter((x) => crowd.has(x));
    if (out.length) await p.ref.update({ likedBy: FieldValue.arrayRemove(...out) });
  }
  for (const n of (await db.collection(`users/${mine}/notifications`).get()).docs) if (crowd.has(n.get('from'))) await n.ref.delete();
  console.log('Wiped.');
}

async function fill() {
  const ready = [];
  for (const item of made.posts) if (await cut(item)) ready.push(item);
  for (const post of ready) { post.id = newId(); }
  for (const p of people) {
    const theirs = await db.doc(`handles/${p.handle}`).get();
    if (theirs.exists && theirs.get('uid') !== uidOf(p.handle)) throw new Error('The handle of a demo person is taken by somebody');
  }
  await each(people, async (p) => {
    const uid = uidOf(p.handle), said = bios[p.theme];
    const face = ready.find((x) => x.by === p.handle && !x.film);
    const fields = { name: p.name, handle: p.handle, bio: chance() < 0.8 ? said[whole(0, said.length - 1)] : '', demo: true };
    if (face && p.kind !== 'n') fields.avatarPostID = face.id;
    if (p.kind === 'p') fields.private = true;
    fields.friends = ['everyone', 'everyone', 'friends', 'nobody'][whole(0, 3)];
    await db.doc(`users/${uid}`).set(fields);
    await db.doc(`handles/${p.handle}`).set({ uid, demo: true });
  }, 1);
  // Friends among each other.
  const pairs = [];
  for (const p of people) for (const q of mix(people).slice(0, whole(1, 7))) if (p !== q) pairs.push([p, q]);
  await each(pairs, async ([p, q]) => {
    await db.doc(`users/${uidOf(p.handle)}/edges/${uidOf(q.handle)}`).set({ status: 'friend', demo: true });
    await db.doc(`users/${uidOf(q.handle)}/edges/${uidOf(p.handle)}`).set({ status: 'friend', demo: true });
  });
  let talk = 0;
  const all = people.map((p) => uidOf(p.handle));
  // The first posts of trends before their answers.
  for (const part of [ready.filter((x) => !x.to), ready.filter((x) => x.to?.id)]) await each(part, async (post) => {
    const uid = uidOf(post.by), revision = newId();
    await put(post, 'media', uid, post.id, revision);
    const known = Math.pow(chance(), 2.2); // most are quiet, a few are everywhere
    const fields = { author: uid, caption: post.caption, revision, thumb: true, published: ago(post.hours), audience: post.private ? 'friends' : 'all',
      likedBy: mix(all.filter((x) => x !== uid)).slice(0, Math.round(known * 85)), demo: true };
    if (post.to) fields.challenge = post.to.id;
    if (post.film) fields.film = { length: post.media.seconds, sound: false };
    if (post.song) fields.music = songOf(post.song);
    await db.doc(`posts/${post.id}`).set(fields);
    if (post.private) return;
    const lines = mix([...new Set([...themes[post.theme].talk, ...mix(always).slice(0, 8)])]).slice(0, Math.round(known * 11 + chance() * 2));
    const roots = [];
    for (const [n, text] of lines.entries()) {
      const id = newId(), who = all[whole(0, all.length - 1)];
      if (who === uid) continue;
      const when = post.hours * (0.92 - 0.8 * (n / lines.length));
      await db.doc(`posts/${post.id}/comments/${id}`).set({ author: who, text, created: ago(when), demo: true, likedBy: mix(all.filter((x) => x !== who)).slice(0, whole(0, 1) * whole(0, 9)) });
      roots.push([id, when]); talk++;
    }
    for (const [id, when] of roots) if (chance() < 0.22) {
      await db.doc(`posts/${post.id}/comments/${newId()}`).set({ author: uid, text: back[whole(0, back.length - 1)], created: ago(when * 0.7), demo: true, parent: id }); talk++;
    }
  }, 8);
  console.log(`Posts ${ready.length}, comments ${talk}`);
  await each(ready.filter((x) => !x.private), (post) => refreshCommentPreview(db, post.id));
  for (const id of new Set(ready.map((x) => x.to?.id).filter(Boolean))) await refreshLeader(db, id);
}

async function drop() {
  for (const old of (await db.collection('drops').where('demo', '==', true).get()).docs) if (crowd.has(old.get('author'))) await db.recursiveDelete(old.ref);
  let n = 0;
  for (const item of made.drops) {
    if (!(await cut(item))) continue;
    const uid = uidOf(item.by), id = newId(), revision = newId();
    await put(item, 'drops', uid, id, revision);
    const fields = { author: uid, caption: item.caption, revision, thumb: true, published: ago(item.hours), audience: item.friends ? 'friends' : 'all', demo: true };
    if (item.film) fields.film = { length: item.media.seconds, sound: false };
    if (item.song) fields.music = songOf(item.song);
    await db.doc(`drops/${id}`).set(fields); n++;
  }
  console.log(`Drops ${n}`);
}

// Friends, invitations both ways, blocked people and conversations of the owner's account. Nearly all of it without a
// push message: an invitation only speaks up when it is new, and a message only when its conversation is there already.
const cast = (() => {
  const line = mix(people.filter((p) => p.kind !== 'q' && p.kind !== 'p')), closed = people.filter((p) => p.kind === 'p');
  return { friends: [...line.slice(0, 24), ...closed.slice(0, 4)], coming: [...line.slice(24, 33), closed[4]], sent: [...line.slice(33, 38), closed[5]], blocked: line.slice(38, 44),
    news: line.slice(44, 52) };
})();
async function ties() {
  const mine = await owner();
  const both = async (p, one, other) => {
    const uid = uidOf(p.handle);
    await db.doc(`users/${uid}/edges/${mine}`).set({ status: other, demo: true });
    await db.doc(`users/${mine}/edges/${uid}`).set({ status: one, demo: true });
  };
  for (const p of cast.friends) await both(p, 'friend', 'friend');
  for (const p of cast.coming) { await both(p, 'sent', 'sent'); await db.doc(`users/${mine}/edges/${uidOf(p.handle)}`).set({ status: 'incoming', demo: true }); }
  for (const p of cast.sent) await both(p, 'sent', 'incoming');
  for (const p of cast.blocked) await db.doc(`users/${mine}/blocks/${uidOf(p.handle)}`).set({ created: FieldValue.serverTimestamp(), demo: true });
  const said = [['Hey! Are you coming on Saturday?', 'We start at 8', 'Bring the speaker 🙏'], ['That last photo of yours 🔥'], ['Which app did you edit this in?', 'Ah wait, it was this one 😂'],
    ['Long time no see!', 'Coffee this week?'], ['I posted something you will like', 'Trend it if you dare'], ['Happy birthday!! 🎉', 'Or is it next month?'], ['Can you send me the song from your Drop?']];
  const asks = [['Hi! I love your posts. Can I use one for my project?'], ['Hey, do we know each other from Warsaw?'], ['Where did you buy that jacket?']];
  const talks = [...said.map((texts, n) => [cast.friends[n * 3], texts, 'open']), ...asks.map((texts, n) => [cast.news[n], texts, 'request'])];
  const threads = [];
  for (const [n, [p, texts, status]] of talks.entries()) {
    const uid = uidOf(p.handle), members = [uid, mine].sort(), id = members.join('_'), first = 1 + n * 7;
    await Promise.all(texts.map((text, i) => db.doc(`threads/${id}/messages/${newId()}`).set({ from: uid, text, created: ago(first - i * 0.05), demo: true })));
    threads.push([id, { members, starter: uid, status, last: texts.at(-1), lastFrom: uid, updated: ago(first - (texts.length - 1) * 0.05), seen: { [uid]: ago(first) }, demo: true }]);
  }
  await wait(75);
  for (const [id, fields] of threads) await db.doc(`threads/${id}`).set(fields);
  console.log(`Friends ${cast.friends.length}, invitations ${cast.coming.length}, sent ${cast.sent.length}, blocked ${cast.blocked.length}, conversations ${threads.length}`);
}

// A handful of real notifications, one of each kind, some seconds apart.
async function news() {
  const mine = await owner(), [a, b, c, d, e, f, g, h] = cast.news.map((p) => uidOf(p.handle)), friend = uidOf(cast.friends[0].handle);
  const me = await db.doc(`users/${mine}`).get();
  const own = (await db.collection('posts').where('author', '==', mine).get()).docs.sort((x, y) => y.get('published').toMillis() - x.get('published').toMillis());
  const open = own.find((x) => x.get('audience') === 'all' && !x.get('challenge')) ?? own[0];
  const did = [];
  const step = async (name, work) => { try { await work(); did.push(name); } catch (error) { console.log(`${name} failed: ${error.code ?? error.name}`); } await wait(6); };
  await step('invite', async () => { await db.doc(`users/${d}/edges/${mine}`).set({ status: 'sent', demo: true }); await db.doc(`users/${mine}/edges/${d}`).set({ status: 'incoming', demo: true }); });
  await step('accepted', async () => { const uid = uidOf(cast.sent[0].handle); await db.doc(`users/${uid}/edges/${mine}`).set({ status: 'friend', demo: true }); await db.doc(`users/${mine}/edges/${uid}`).update({ status: 'friend' }); });
  if (open) {
    await step('like', () => open.ref.update({ likedBy: FieldValue.arrayUnion(e) }));
    await step('comment', () => db.doc(`posts/${open.id}/comments/${newId()}`).set({ author: f, text: 'This is so good 🔥', created: FieldValue.serverTimestamp(), demo: true }));
  }
  const answer = async (uid, theme, fields) => {
    const item = { media: { key: `news-${theme}`, url: still(photos[theme][0]) }, film: false }, id = newId(), revision = newId();
    if (!(await cut(item))) throw new Error('No picture');
    await put(item, 'media', uid, id, revision);
    await db.doc(`posts/${id}`).set({ author: uid, revision, thumb: true, likedBy: [], published: FieldValue.serverTimestamp(), audience: 'all', demo: true, ...fields });
  };
  if (open?.get('audience') === 'all') await step('challenge', () => answer(g, 'mountain', { caption: 'Beat this.', challenge: open.get('challenge') ?? open.id }));
  await step('mention', () => answer(h, 'coffee', { caption: `Coffee with @${me.get('handle')} ☕️` }));
  await step('friend post', () => answer(friend, 'city', { caption: 'Look what I found today.' }));
  await step('message', async () => {
    const id = [friend, mine].sort().join('_');
    await db.doc(`threads/${id}/messages/${newId()}`).set({ from: friend, text: 'Are you there? 👀', created: FieldValue.serverTimestamp(), demo: true });
    await db.doc(`threads/${id}`).update({ last: 'Are you there? 👀', lastFrom: friend, updated: FieldValue.serverTimestamp() });
  });
  console.log(`Sent: ${did.join(', ')}`);
}

const steps = { wipe, fill, drops: drop, ties, news };
for (const name of stage === 'all' ? ['wipe', 'fill', 'drops', 'ties', 'news'] : [stage]) { if (!steps[name]) throw new Error('Unknown step'); await steps[name](); }
