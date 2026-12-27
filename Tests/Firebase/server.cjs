// Runs in the emulator: what the Cloud Functions work out about hearts, comments and trends.
const assert = require('node:assert');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { refreshHearts } = require('./functions/hearts');
const { refreshCommentPreview } = require('./functions/preview');
const { refreshLeader } = require('./functions/trends');

initializeApp({ projectId: 'demo-server' });
const db = getFirestore();
const post = (id, author, at, extra = {}) => db.doc(`posts/${id}`).set({ author, audience: 'all', published: Timestamp.fromMillis(at), score: 0, ...extra });
const like = (id, uid) => db.doc(`posts/${id}/likes/${uid}`).set({ uid, at: Timestamp.now() });

(async () => {
  await post('root', 'ann', 1);
  await post('second', 'bob', 2, { challenge: 'root' });
  await post('third', 'cat', 3, { challenge: 'root' });
  await post('closed', 'dan', 4, { challenge: 'root', audience: 'friends', score: 99 });
  assert.equal(await refreshLeader(db, 'root'), null);
  assert.equal((await db.doc('posts/root').get()).get('trendCount'), 3);

  // The author's own heart shows, but does not count for the place.
  await Promise.all([like('third', 'cat'), like('third', 'ann'), like('third', 'bob')]);
  await refreshHearts(db, 'third');
  let third = await db.doc('posts/third').get();
  assert.deepEqual([third.get('likeCount'), third.get('selfLiked'), third.get('score')], [3, true, 2]);
  for (const author of ['ann', 'ann', 'cat']) await third.ref.collection('comments').add({ author, text: 'x', created: Timestamp.now() });
  await refreshCommentPreview(db, 'third');
  third = await third.ref.get();
  assert.deepEqual([third.get('commentCount'), third.get('talkers'), third.get('score')], [3, 1, 3]);

  const change = await refreshLeader(db, 'root');
  assert.equal(change.leader.id, 'third');
  assert.equal(change.before.id, 'root');
  assert.equal((await db.doc('posts/root').get()).get('trendLeader'), 'third');

  await third.ref.delete();
  assert.equal((await refreshLeader(db, 'root')).leader.id, 'root');
  await db.doc('posts/second').delete();
  await refreshLeader(db, 'root');
  assert.equal((await db.doc('posts/root').get()).get('trendCount'), 0);
  console.log('server numbers passed');
  process.exit(0);
})().catch((error) => { console.error(error); process.exit(1); });
