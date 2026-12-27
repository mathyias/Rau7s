// Temporary helper: fills the Firebase project with clearly marked demo profiles and posts (and removes them again).
// Every demo document carries demo: true. Usage: node seed-demo.mjs clean|seed|fresh <viewer-handle>, or: cut <folder>
// to make the pictures and films only. fresh = clean, then seed.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import { drops, people, posts, uidOf } from './seed-posts.mjs';

const require = createRequire(import.meta.url);
const [stage, target] = process.argv.slice(2);
const wait = (seconds) => new Promise((done) => setTimeout(done, seconds * 1000));

async function fetchClip(id, folder) {
  const file = `${folder}/${id}.mp4`;
  if (existsSync(file)) return file;
  for (const size of [1080, 720]) {
    for (let tries = 0; tries < 6; tries++) {
      await wait(3);
      const answer = await fetch(`https://assets.mixkit.co/videos/${id}/${id}-${size}.mp4`, { headers: { 'User-Agent': 'demo-media-fetch/1.0' } });
      if (answer.status === 429) { await wait(30); continue; }
      if (!answer.ok) break;
      writeFileSync(file, Buffer.from(await answer.arrayBuffer()));
      return file;
    }
  }
  throw new Error(`Clip ${id} could not be fetched`);
}

// Cuts the 4:5 the app shows. The cover is the first frame, so nothing jumps when the film starts.
async function cut(folder, list = posts) {
  mkdirSync(folder, { recursive: true });
  for (const post of list) {
    const clip = await fetchClip(post.clip, folder);
    const out = `${folder}/${post.key}`;
    const x = post.x ?? 0.5, y = post.y ?? 0.5;
    const frame = `crop='min(iw,ih*0.8)':'min(ih,iw*1.25)':'clip(iw*${x}-ow/2,0,iw-ow)':'clip(ih*${y}-oh/2,0,ih-oh)',scale=1080:1350:flags=lanczos,setsar=1`;
    const run = (...args) => execFileSync('ffmpeg', ['-v', 'error', '-y', ...args]);
    run('-ss', `${post.at}`, '-i', clip, '-frames:v', '1', '-vf', frame, '-q:v', '2', `${out}.jpg`);
    run('-i', `${out}.jpg`, '-vf', 'scale=576:720:flags=lanczos', '-q:v', '4', `${out}-thumb.jpg`);
    if (!post.photo) {
      run('-ss', `${post.at}`, '-t', `${post.length}`, '-i', clip, '-vf', `${frame},fps=30,format=yuv420p`, '-an', '-c:v', 'libx264',
        '-profile:v', 'high', '-preset', 'medium', '-crf', '21', '-maxrate', '4500k', '-bufsize', '9000k', '-g', '60', '-movflags', '+faststart', `${out}.mp4`);
      post.seconds = Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', `${out}.mp4`]).toString());
    }
    console.log(`Cut ${post.key} ${post.seconds ?? 'photo'}`);
  }
}

if (stage === 'cut' || stage === 'cutdrops') {
  await cut(target, stage === 'cut' ? posts : drops);
  process.exit(0);
}

const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { getStorage } = require('firebase-admin/storage');
const { refreshCommentPreview } = require('./preview.js');
const { refreshLeader } = require('./trends.js');
const project = process.env.FIREBASE_PROJECT_ID;
initializeApp({ credential: cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT)), projectId: project });
const db = getFirestore();
const ago = (hours) => Timestamp.fromMillis(Date.now() - hours * 3600 * 1000);
const newId = () => randomUUID().toUpperCase();

async function bucket() {
  for (const name of [`${project}.firebasestorage.app`, `${project}.appspot.com`]) {
    const b = getStorage().bucket(name);
    const [exists] = await b.exists().catch(() => [false]);
    if (exists) return b;
  }
  throw new Error('Storage bucket not found');
}

async function viewerUid() {
  const snap = await db.doc(`handles/${target}`).get();
  if (!snap.exists) throw new Error('No account with this handle');
  return snap.data().uid;
}

async function seed() {
  const me = await viewerUid();
  const store = await bucket();
  await cut('media');
  const ids = Object.fromEntries(posts.map((post) => [post.key, newId()]));
  for (const p of people) {
    const uid = uidOf(p.handle);
    const theirs = await db.doc(`handles/${p.handle}`).get();
    if (theirs.exists && theirs.data().uid !== uid) throw new Error(`The handle of a demo person is taken by somebody`);
    await db.doc(`users/${uid}`).set({ name: p.name, handle: p.handle, bio: p.bio, avatarPostID: ids[p.face], demo: true });
    await db.doc(`handles/${p.handle}`).set({ uid, demo: true });
    const sides = { friend: ['friend', 'friend'], invite: ['incoming', 'sent'] }[p.relation];
    if (!sides) continue;
    await db.doc(`users/${me}/edges/${uid}`).set({ status: sides[0], demo: true });
    await db.doc(`users/${uid}/edges/${me}`).set({ status: sides[1], demo: true });
  }
  for (const post of posts) {
    const uid = uidOf(post.by), id = ids[post.key], revision = newId();
    const put = (file, name, contentType) => store.upload(`media/${file}`, { destination: `media/${uid}/${id}/${name}`, metadata: { contentType } });
    const files = [put(`${post.key}.jpg`, `public_${revision}.jpg`, 'image/jpeg'), put(`${post.key}-thumb.jpg`, `thumb_${revision}.jpg`, 'image/jpeg')];
    if (!post.photo) files.push(put(`${post.key}.mp4`, `film_${revision}.mp4`, 'video/mp4'));
    await Promise.all(files);
    const fields = { author: uid, caption: post.caption, revision, thumb: true, published: ago(post.hours), likedBy: post.likes.map(uidOf), demo: true };
    if (post.to) fields.challenge = ids[post.to];
    if (!post.photo) fields.film = { length: post.seconds, sound: false };
    if (post.music) {
      const song = JSON.parse(readFileSync('RAU7S/Music/songs.json', 'utf8')).find((s) => s.id === post.music[0]);
      if (song) fields.music = { song: song.id, start: song.start, words: post.music[1] };
    }
    await db.doc(`posts/${id}`).set(fields);
    // The comments came one after another in the time since the post.
    const roots = post.talk.map(() => newId());
    const rows = post.talk.map(([who, text, likes = 0], i) => ({ id: roots[i], who, text, when: post.hours * (0.9 - 0.75 * (i / post.talk.length)),
      likedBy: people.map((p) => p.handle).filter((h) => h !== who).slice(0, likes).map(uidOf) }));
    for (const [root, who, text] of post.reply ?? []) rows.push({ id: newId(), who, text, parent: roots[root], when: post.hours * 0.1, likedBy: [] });
    await Promise.all(rows.map(({ id: comment, who, text, parent, when, likedBy }) => db.doc(`posts/${id}/comments/${comment}`).set({
      author: uidOf(who), text, created: ago(when), demo: true, ...(parent ? { parent } : {}), ...(likedBy.length ? { likedBy } : {}),
    })));
    await refreshCommentPreview(db, id);
    console.log(`Posted ${post.key}`);
  }
  for (const root of new Set(posts.map((post) => post.to).filter(Boolean))) await refreshLeader(db, ids[root]);
  console.log('Demo content created.');
}

async function clean() {
  const me = await viewerUid();
  const store = await bucket();
  // Also the demo people of an earlier run, whose names may have been others.
  const marked = (await db.collection('users').where('demo', '==', true).get()).docs.filter((d) => d.id.startsWith('demo-'));
  const handles = new Set([...people.map((p) => p.handle), ...marked.map((d) => d.id.slice(5))]);
  for (const name of handles) {
    const uid = uidOf(name);
    const owned = await db.collection('posts').where('author', '==', uid).get();
    for (const post of owned.docs) await db.recursiveDelete(post.ref);
    await store.deleteFiles({ prefix: `media/${uid}/` });
    await db.recursiveDelete(db.doc(`users/${uid}`));
    await db.doc(`users/${me}/edges/${uid}`).delete();
    const handle = db.doc(`handles/${name}`);
    if ((await handle.get()).data()?.uid === uid) await handle.delete();
    console.log(`Removed ${owned.size} demo posts`);
  }
  // What real people have posted stays; only its number is written here.
  const rest = await db.collection('posts').get();
  console.log(`Posts that are not demo: ${rest.docs.filter((d) => !d.get('demo')).length}`);
  console.log('Demo content removed.');
}

if (stage === 'clean' || stage === 'fresh') await clean();
if (stage === 'seed' || stage === 'fresh') await seed();
// The app only takes a profile picture from the person's own posts.
if (stage === 'faces') for (const p of people) {
  const post = posts.find((x) => x.key === p.face);
  if (post.by !== p.handle) throw new Error(`The face of ${p.handle} is somebody else's post`);
  const own = (await db.collection('posts').where('author', '==', uidOf(p.handle)).get()).docs.find((d) => d.get('caption') === post.caption);
  if (!own) throw new Error('Post not found');
  await db.doc(`users/${uidOf(p.handle)}`).update({ avatarPostID: own.id });
  console.log(`Face ${p.handle}`);
}
// Asked for by the owner: the posts of the one account named, with their files. Nobody else's.
if (stage === 'posts') {
  const uid = await viewerUid(), store = await bucket();
  const own = await db.collection('posts').where('author', '==', uid).get();
  const profile = db.doc(`users/${uid}`), face = (await profile.get()).get('avatarPostID');
  for (const post of own.docs) {
    if (face === post.id) await profile.update({ avatarPostID: '' });
    await db.recursiveDelete(post.ref);
    await store.deleteFiles({ prefix: `media/${uid}/${post.id}/` });
  }
  const rest = (await db.collection('posts').get()).docs;
  console.log(`Deleted ${own.size} posts; left: ${rest.filter((d) => d.get('demo')).length} demo, ${rest.filter((d) => !d.get('demo')).length} other`);
}
// Drops of the demo people; they last 24 hours like any other. Those of an earlier run go first.
if (stage === 'drops') {
  const store = await bucket();
  for (const old of (await db.collection('drops').where('demo', '==', true).get()).docs) {
    await db.recursiveDelete(old.ref);
    await store.deleteFiles({ prefix: `drops/${old.get('author')}/${old.id}/` });
  }
  await cut('media', drops);
  for (const drop of drops) {
    const uid = uidOf(drop.by), id = newId(), revision = newId();
    if (!(await db.doc(`users/${uid}`).get()).exists) { console.log(`No ${drop.by}`); continue; }
    const put = (file, name, contentType) => store.upload(`media/${file}`, { destination: `drops/${uid}/${id}/${name}`, metadata: { contentType } });
    const files = [put(`${drop.key}.jpg`, `public_${revision}.jpg`, 'image/jpeg'), put(`${drop.key}-thumb.jpg`, `thumb_${revision}.jpg`, 'image/jpeg')];
    if (!drop.photo) files.push(put(`${drop.key}.mp4`, `film_${revision}.mp4`, 'video/mp4'));
    await Promise.all(files);
    const fields = { author: uid, caption: drop.caption, revision, thumb: true, published: ago(drop.hours), audience: drop.friends ? 'friends' : 'all', demo: true };
    if (!drop.photo) fields.film = { length: drop.seconds, sound: false };
    if (drop.music) {
      const song = JSON.parse(readFileSync('RAU7S/Music/songs.json', 'utf8')).find((s) => s.id === drop.music[0]);
      if (song) fields.music = { song: song.id, start: song.start, words: drop.music[1] };
    }
    await db.doc(`drops/${id}`).set(fields);
    console.log(`Dropped ${drop.key}`);
  }
}
if (!['clean', 'seed', 'fresh', 'faces', 'posts', 'drops'].includes(stage)) throw new Error('Use clean, seed or fresh');
