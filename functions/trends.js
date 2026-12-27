// The place in a trend. The app works it out in the same way (Post.score and Post.ranks in Library.swift): every other
// person counts once for a heart and once for writing something; of two equal posts the older one stands first. The sum is
// kept on every post as "score" (hearts.js, preview.js), so the best answer is one read, however many there are.
const score = (post) => post.score ?? 0;
const age = (post) => post.published?.toMillis?.() ?? Number.MAX_SAFE_INTEGER;
const rank = (posts) => [...posts].sort((a, b) => score(b) - score(a) || age(a) - age(b) || (a.id < b.id ? -1 : 1));

// Writes onto the first post of a trend who leads it, how many posts are in it and how much is going on (Discover asks for
// the busiest). Returns the leader before and the one now when they differ.
async function refreshLeader(db, rootId) {
  const root = db.doc(`posts/${rootId}`);
  const answers = db.collection('posts').where('challenge', '==', rootId).where('audience', '==', 'all');
  const size = (await answers.count().get()).data().count;
  return db.runTransaction(async (tx) => {
    const first = await tx.get(root);
    // What only friends may see takes no part in a public trend.
    if (!first.exists || ['friends', 'held'].includes(first.get('audience'))) return null;
    if (!size) {
      if (first.get('trendCount')) tx.update(root, { trendCount: 0, trendHeat: 0, trendLeader: rootId });
      return null;
    }
    const best = await tx.get(answers.orderBy('score', 'desc').orderBy('published', 'asc').limit(1));
    const before = first.get('trendLeader') ?? rootId;
    const last = before === rootId ? first : await tx.get(db.doc(`posts/${before}`));
    const posts = [first, ...best.docs].map((doc) => ({ id: doc.id, ...doc.data() }));
    const [leader] = rank(posts);
    const heat = posts.reduce((sum, post) => sum + score(post), 0) + 2 * (size + 1);
    const known = first.get('trendHeat') ?? 0;
    const moved = leader.id !== before;
    // Small changes of a busy trend are not worth a write each.
    if (moved || first.get('trendCount') !== size + 1 || Math.abs(heat - known) > known * 0.02) {
      tx.update(root, { trendLeader: leader.id, trendCount: size + 1, trendHeat: heat });
    }
    return moved ? { leader, before: last.exists ? { id: last.id, ...last.data() } : null } : null;
  });
}

module.exports = { score, rank, refreshLeader };
