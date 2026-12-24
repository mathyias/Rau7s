// The talk of a post, written onto the post itself: how many comments there are, and a few of them (the two newest
// and the two most liked, top level only). A card of the feed shows them at once, before its own listener has loaded
// the whole thread. Used by the trigger in index.js and by the one-off backfill in backfill.js.
async function refreshCommentPreview(db, postId) {
  const ref = db.doc(`posts/${postId}`);
  const snapshot = await ref.get();
  if (!snapshot.exists) return false;
  const comments = ref.collection('comments');
  const total = (await comments.count().get()).data().count;
  const rows = (await comments.orderBy('created', 'desc').limit(60).get()).docs
    .map((doc) => ({ id: doc.id, ...doc.data() }))
    .filter((row) => !row.parent);
  const likes = (row) => (row.likedBy ?? []).length;
  const chosen = new Map();
  for (const row of [...rows.slice(0, 2), ...[...rows].sort((a, b) => likes(b) - likes(a)).slice(0, 2)]) {
    chosen.set(row.id, {
      id: row.id, author: row.author, text: String(row.text ?? '').slice(0, 300),
      created: row.created ?? null, likes: likes(row),
    });
  }
  // How many other people have written here: one part of the place in a trend (the score in Library.swift and trends.js).
  const author = snapshot.get('author');
  const writers = (await comments.select('author').limit(2000).get()).docs.map((doc) => doc.get('author'));
  const talkers = new Set(writers.filter((uid) => uid !== author)).size;
  await ref.update({ commentCount: total, commentPreview: [...chosen.values()], talkers });
  return true;
}

module.exports = { refreshCommentPreview };
