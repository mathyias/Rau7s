// Temporary helper: fills the Firebase project with a few clearly marked demo profiles and posts
// (and removes them again). Every demo document carries demo: true. Usage: node seed-demo.mjs seed|clean <viewer-handle>
import { readFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore, Timestamp, FieldValue } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import sharp from 'sharp';

const [stage, viewerHandle] = process.argv.slice(2);
const project = process.env.FIREBASE_PROJECT_ID;
const key = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT);
initializeApp({ credential: cert(key), projectId: project });
const db = getFirestore();

async function bucket() {
  for (const name of [`${project}.firebasestorage.app`, `${project}.appspot.com`]) {
    const b = getStorage().bucket(name);
    const [exists] = await b.exists().catch(() => [false]);
    if (exists) return b;
  }
  throw new Error('Storage bucket not found');
}

async function viewerUid() {
  const snap = await db.doc(`handles/${viewerHandle}`).get();
  if (!snap.exists) throw new Error(`No account with the handle ${viewerHandle}`);
  return snap.data().uid;
}

const people = [
  { handle: 'ola_n', name: 'Ola Nowak', bio: 'Góry, kawa i dobre światło.', relation: 'friend' },
  { handle: 'michal_w', name: 'Michał W.', bio: 'Fotografia uliczna. Warszawa.', relation: 'friend' },
  { handle: 'kasia_89', name: 'Kasia', bio: 'Podróże i spontaniczne decyzje.', relation: 'friend' },
  { handle: 'krzysiek_p', name: 'Krzysiek P.', bio: 'Rower, las, cisza.', relation: 'invite' },
  { handle: 'natalia_k', name: 'Natalia K.', bio: '', relation: 'stranger' },
];
const uidOf = (handle) => `demo-${handle}`;

const looks = [
  { set: 'coast', op: 'none' }, { set: 'ridge', op: 'none' },
  { set: 'coast', op: 'flop' }, { set: 'ridge', op: 'flop' },
  { set: 'coast', op: 'gray' }, { set: 'ridge', op: 'warm' },
  { set: 'coast', op: 'cool' }, { set: 'ridge', op: 'gray' },
];
const posts = [
  { by: 'ola_n', look: 1, hours: 2, caption: 'Wieczór nad doliną. Ciszej już nie będzie.', likes: ['michal_w', 'kasia_89', 'natalia_k'] },
  { by: 'michal_w', look: 0, hours: 5, caption: 'Kawa na plaży zanim zrobi się tłoczno.', likes: ['ola_n', 'kasia_89'] },
  { by: 'kasia_89', look: 2, hours: 9, caption: 'Spontaniczny weekend, bez planu.', likes: ['ola_n'] },
  { by: 'natalia_k', look: 4, hours: 14, caption: 'Czerń i biel.', likes: ['michal_w', 'krzysiek_p'] },
  { by: 'ola_n', look: 5, hours: 26, caption: 'Szlak, który wart był wczesnej pobudki.', likes: ['kasia_89', 'michal_w', 'krzysiek_p', 'natalia_k'] },
  { by: 'krzysiek_p', look: 3, hours: 31, caption: 'Z roweru.', likes: [] },
  { by: 'michal_w', look: 6, hours: 50, caption: 'Zimny poranek nad wodą.', likes: ['ola_n'] },
  { by: 'natalia_k', look: 7, hours: 72, caption: 'Powrót.', likes: ['kasia_89'] },
];
const talk = [
  { post: 0, items: [['michal_w', 'Świetne światło!'], ['kasia_89', 'Gdzie to jest?']],
    reply: [[1, 'ola_n', 'Dolomity, trzecie przejście z lewej.']] },
  { post: 1, items: [['ola_n', 'Poproszę taką kawę.']], reply: [] },
];

async function variant(file, op) {
  let img = sharp(file).rotate();
  if (op === 'flop') img = img.flop();
  if (op === 'gray') img = img.grayscale();
  if (op === 'warm') img = img.modulate({ saturation: 1.25, hue: -12 });
  if (op === 'cool') img = img.modulate({ saturation: 1.1, hue: 18 });
  return img.jpeg({ quality: 88 }).toBuffer();
}

async function seed() {
  const me = await viewerUid();
  const store = await bucket();
  for (const p of people) {
    const uid = uidOf(p.handle);
    await db.doc(`users/${uid}`).set({ name: p.name, handle: p.handle, bio: p.bio, avatarPostID: '', demo: true });
    await db.doc(`handles/${p.handle}`).set({ uid, demo: true });
    const mine = db.doc(`users/${me}/edges/${uid}`);
    const theirs = db.doc(`users/${uid}/edges/${me}`);
    if (p.relation === 'friend') {
      await mine.set({ status: 'friend', demo: true });
      await theirs.set({ status: 'friend', demo: true });
    } else if (p.relation === 'invite') {
      await mine.set({ status: 'incoming', demo: true });
      await theirs.set({ status: 'sent', demo: true });
    }
  }
  const ids = [];
  for (const [index, spec] of posts.entries()) {
    const uid = uidOf(spec.by);
    const id = randomUUID().toUpperCase();
    const revision = randomUUID().toUpperCase();
    const look = looks[spec.look];
    for (let frame = 0; frame < 5; frame++) {
      const data = await variant(`RAU7S/Samples/${look.set}${frame}.jpg`, look.op);
      await store.file(`media/${uid}/${id}/frame${frame}.jpg`).save(data, { contentType: 'image/jpeg' });
      if (frame === 2) {
        await store.file(`media/${uid}/${id}/public_${revision}.jpg`).save(data, { contentType: 'image/jpeg' });
      }
    }
    await db.doc(`posts/${id}`).set({
      author: uid, caption: spec.caption, revision,
      published: Timestamp.fromMillis(Date.now() - spec.hours * 3600 * 1000),
      likedBy: spec.likes.map(uidOf), demo: true,
    });
    ids.push(id);
    console.log(`Post ${index + 1}/${posts.length} by ${spec.by}`);
  }
  for (const thread of talk) {
    const roots = [];
    for (const [i, [who, text]] of thread.items.entries()) {
      const cid = randomUUID().toUpperCase();
      roots.push(cid);
      await db.doc(`posts/${ids[thread.post]}/comments/${cid}`).set({
        author: uidOf(who), text, created: Timestamp.fromMillis(Date.now() - (90 - i * 20) * 60000), demo: true });
    }
    for (const [rootIndex, who, text] of thread.reply) {
      await db.doc(`posts/${ids[thread.post]}/comments/${randomUUID().toUpperCase()}`).set({
        author: uidOf(who), text, parent: roots[rootIndex], created: Timestamp.fromMillis(Date.now() - 30 * 60000), demo: true });
    }
  }
  console.log('Demo content created.');
}

async function clean() {
  const me = await viewerUid();
  const store = await bucket();
  for (const p of people) {
    const uid = uidOf(p.handle);
    const owned = await db.collection('posts').where('author', '==', uid).get();
    for (const post of owned.docs) await db.recursiveDelete(post.ref);
    await store.deleteFiles({ prefix: `media/${uid}/` }).catch(() => {});
    await db.recursiveDelete(db.doc(`users/${uid}`));
    await db.doc(`users/${me}/edges/${uid}`).delete();
    await db.doc(`handles/${p.handle}`).delete();
  }
  console.log('Demo content removed.');
}

if (stage === 'seed') await seed();
else if (stage === 'clean') await clean();
else throw new Error('Use seed or clean');
