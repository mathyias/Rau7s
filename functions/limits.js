// How often somebody may ask for something without a person looking: limits/{hash} = { count, expires }.
const { createHash } = require('crypto');
const { Timestamp } = require('firebase-admin/firestore');

/** False when `who` has asked for `name` more than `most` times in the running stretch of `minutes`. */
async function allow(db, name, who, most, minutes, now = Date.now()) {
  const length = minutes * 60000, turn = Math.floor(now / length);
  // Addresses are never kept as they are.
  const id = createHash('sha256').update(`${name}|${who}|${turn}`).digest('hex').slice(0, 40);
  const ref = db.doc(`limits/${id}`);
  return db.runTransaction(async (tx) => {
    const count = (await tx.get(ref)).get('count') ?? 0;
    if (count >= most) return false;
    tx.set(ref, { count: count + 1, expires: Timestamp.fromMillis((turn + 2) * length) });
    return true;
  });
}

module.exports = { allow };
