// A number that very many people push up at once (the uses of a tag, of a sound) stands in one document, and a document
// takes only about one write a second. So once it is above 200 only some of the pushes are written down, and each of
// those counts for the ones that are not: at 20 000 one in a hundred, for a hundred. On average the number stays right.
const { FieldValue } = require('firebase-admin/firestore');

const share = (known, chance = Math.random()) => {
  const each = Math.max(1, Math.round(known / 200));
  return each === 1 || chance < 1 / each ? each : 0;
};

/** Adds delta (1 or -1) to the number in `field`; `more` is written along with it. */
async function push(ref, field, delta, more) {
  const known = (await ref.get()).get(field) ?? 0;
  const count = share(known);
  if (count) await ref.set({ ...more, [field]: FieldValue.increment(delta * count) }, { merge: true });
}

module.exports = { share, push };
