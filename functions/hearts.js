// Hearts lie one by one under a post: posts/{post}/likes/{uid} = { uid, at }. Only the numbers stand on the post itself:
// likeCount (all of them), selfLiked (one of them is the author's) and score, which decides the place in a trend.
//
// Every heart asks for a new count, but a document takes only about one write a second. So the more hearts a post has, the
// fewer of them bring its number up to date: up to 200 every one does, at 20 000 about one in a hundred. The number then
// lags by about one per cent and is right again with the next count.
const due = (known, chance = Math.random()) => known < 200 || chance < 200 / known;

async function refreshHearts(db, postId, always = false) {
  const ref = db.doc(`posts/${postId}`);
  const post = await ref.get();
  if (!post.exists || (!always && !due(post.get('likeCount') ?? 0))) return false;
  const likes = ref.collection('likes');
  const [all, own] = await Promise.all([likes.count().get(), likes.doc(post.get('author')).get()]);
  const likeCount = all.data().count;
  await ref.update({ likeCount, selfLiked: own.exists, score: likeCount - (own.exists ? 1 : 0) + (post.get('talkers') ?? 0) });
  return true;
}

module.exports = { due, refreshHearts };
