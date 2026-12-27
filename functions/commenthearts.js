// Hearts under comments. Everybody keeps one short list per post, posts/{post}/commentLikes/{uid} = { uid, ids }, which
// nobody else reads: the app asks for that one document instead of a list of everybody at each comment. On the comment
// stands only the number, likeCount. Comments from before still carry a list, likedBy, and both are added up.
const { FieldValue } = require('firebase-admin/firestore');
const { share } = require('./tally');
const { refreshCommentPreview } = require('./preview');

const ID = /^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$/;
const idsOf = (data) => new Set((Array.isArray(data?.ids) ? data.ids : []).filter((id) => ID.test(id)));
const total = (comment) => (comment.likeCount ?? 0) + (comment.likedBy ?? []).length;

/** Somebody's list has changed: the comments that came onto it get one heart more, those that left it one less. */
async function countCommentHearts(db, postId, before, after) {
  const [old, now] = [idsOf(before), idsOf(after)];
  const changes = [...[...now].filter((id) => !old.has(id)).map((id) => [id, 1]), ...[...old].filter((id) => !now.has(id)).map((id) => [id, -1])];
  for (const [id, delta] of changes) {
    const ref = db.doc(`posts/${postId}/comments/${id}`);
    const comment = await ref.get();
    if (!comment.exists) continue;
    const count = share(comment.get('likeCount') ?? 0);
    // Deleted in the meantime: there is nothing left to count.
    if (count) await ref.update({ likeCount: FieldValue.increment(delta * count) }).catch((error) => { if (error.code !== 5) throw error; });
  }
}

/** The number of hearts of a comment has changed. Only one that a card shows, or that now deserves to be shown, matters. */
async function heartsMoved(db, postId, id, comment) {
  const ref = db.doc(`posts/${postId}`);
  const shown = (await ref.get()).get('commentPreview') ?? [];
  const likes = total(comment);
  if (shown.some((row) => row.id === id)) {
    return ref.update({ commentPreview: shown.map((row) => (row.id === id ? { ...row, likes } : row)) });
  }
  const least = Math.min(...[...shown].sort((a, b) => (b.likes ?? 0) - (a.likes ?? 0)).slice(0, 2).map((row) => row.likes ?? 0));
  if (!comment.parent && shown.length && likes > least) await refreshCommentPreview(db, postId);
}

module.exports = { countCommentHearts, heartsMoved, total };
