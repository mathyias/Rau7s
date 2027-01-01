// What friends have put up, laid out for each person: users/{uid}/home/{id} = { author, kind: 'post' | 'drop', at, gone }.
// The app follows this one list instead of asking after every friend. An entry only says that there is something: the
// post itself is read by its own rules, so it opens nothing that would be closed.
const { Timestamp } = require('firebase-admin/firestore');

const DAY = 24 * 3600 * 1000;
const KEPT = 60 * DAY;

const entry = (author, kind, published) => ({
  author, kind, at: published,
  // The database takes it away by itself after this time (a TTL policy in firestore.indexes.json).
  gone: Timestamp.fromMillis(published.toMillis() + (kind === 'drop' ? DAY : KEPT)),
});

async function inBatches(db, list, step) {
  for (let i = 0; i < list.length; i += 400) {
    const batch = db.batch();
    for (const item of list.slice(i, i + 400)) step(batch, item);
    await batch.commit();
  }
}

const friendsOf = async (db, uid) =>
  (await db.collection(`users/${uid}/edges`).where('status', '==', 'friend').select().get()).docs.map((edge) => edge.id);

const closeTo = async (db, uid) => (await db.collection(`users/${uid}/close`).select().get()).docs.map((row) => row.id);

/** Something new: every friend of the author gets an entry, or only the favourites when it is for them alone. */
async function deliver(db, kind, id, data, friends) {
  if (!data?.author || !data.published) return;
  let to = friends ?? await friendsOf(db, data.author);
  if (data.audience === 'close') {
    const picked = new Set(await closeTo(db, data.author));
    to = to.filter((uid) => picked.has(uid));
  }
  await inBatches(db, to, (batch, uid) =>
    batch.set(db.doc(`users/${uid}/home/${id}`), entry(data.author, kind, data.published)));
}

/** It has been taken away. */
async function recall(db, id, author) {
  if (!author) return;
  await inBatches(db, await friendsOf(db, author), (batch, uid) => batch.delete(db.doc(`users/${uid}/home/${id}`)));
}

/** A new friend finds what the other one has put up lately. */
async function introduce(db, uid, author) {
  const [posts, drops] = await Promise.all([
    db.collection('posts').where('author', '==', author).orderBy('published', 'desc').limit(20).get(),
    db.collection('drops').where('author', '==', author).get(),
  ]);
  const fresh = drops.docs.filter((drop) => drop.get('published')?.toMillis() > Date.now() - DAY && drop.get('audience') !== 'close');
  await inBatches(db, [...posts.docs.map((row) => ['post', row]), ...fresh.map((row) => ['drop', row])], (batch, [kind, row]) => {
    if (row.get('published')) batch.set(db.doc(`users/${uid}/home/${row.id}`), entry(author, kind, row.get('published')));
  });
}

/** Picked out as a favourite, or not any more: the Drops for favourites come and go with it. */
async function pick(db, uid, author, on) {
  const drops = await db.collection('drops').where('author', '==', author).get();
  const fresh = drops.docs.filter((drop) => drop.get('audience') === 'close' && drop.get('published')?.toMillis() > Date.now() - DAY);
  await inBatches(db, fresh, (batch, drop) => {
    const ref = db.doc(`users/${uid}/home/${drop.id}`);
    if (on) batch.set(ref, entry(author, 'drop', drop.get('published'))); else batch.delete(ref);
  });
}

/** They are friends no longer. */
async function part(db, uid, author) {
  await db.doc(`users/${uid}/close/${author}`).delete();
  const rows = await db.collection(`users/${uid}/home`).where('author', '==', author).select().get();
  await inBatches(db, rows.docs, (batch, row) => batch.delete(row.ref));
}

module.exports = { friendsOf, deliver, recall, introduce, pick, part };
