// Advertisements of our own, sold straight to whoever wants one. Nothing shows until config/ads says so.
//   config/ads = { on, every }            every how many posts one of them stands in the feed
//   ads/{id}   = { title, text, link, button, active, created }, its picture is ads/{id}.jpg in Storage
//   ads/{id}/views/{uid}, ads/{id}/taps/{uid}   one for each person, written by the app
const { FieldValue } = require('firebase-admin/firestore');

const EVERY = { least: 4, most: 50, usual: 10 };
const HEAVIEST = 3 * 1024 * 1024;

const line = (value, most) => String(value ?? '').replace(/\s+/g, ' ').trim().slice(0, most);

/** What the page of the admin sent, tidied up; a string says what is wrong with it. */
function read(body) {
  const ad = { title: line(body.title, 60), text: line(body.text, 160), button: line(body.button, 24), link: line(body.link, 500) };
  if (!ad.title) return 'Wpisz nazwę reklamodawcy.';
  let url;
  try { url = new URL(ad.link); } catch { return 'Link musi zaczynać się od https://'; }
  if (url.protocol !== 'https:' || url.username || url.password) return 'Link musi zaczynać się od https://';
  ad.link = url.href;
  return ad;
}

/** The picture as the page sends it: a JPEG written as base64. */
function picture(value) {
  const found = /^data:image\/jpeg;base64,([A-Za-z0-9+/]+={0,2})$/.exec(String(value ?? ''));
  if (!found) return null;
  const data = Buffer.from(found[1], 'base64');
  const jpeg = data.length > 100 && data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff;
  return jpeg && data.length <= HEAVIEST ? data : null;
}

/** How often, as a whole number within reason. */
function often(value) {
  const n = Math.round(Number(value));
  return Number.isFinite(n) ? Math.min(EVERY.most, Math.max(EVERY.least, n)) : EVERY.usual;
}

const count = async (query) => (await query.count().get()).data().count;

async function settings(db) {
  const now = (await db.doc('config/ads').get()).data();
  return { on: now?.on === true, every: often(now?.every ?? EVERY.usual) };
}

async function set(db, body, uid) {
  const next = { on: body.on === true, every: often(body.every) };
  await db.doc('config/ads').set({ ...next, by: uid, at: FieldValue.serverTimestamp() });
  return next;
}

async function list(db) {
  const rows = await db.collection('ads').orderBy('created', 'desc').limit(50).get();
  return Promise.all(rows.docs.map(async (row) => {
    const [views, taps] = await Promise.all([count(row.ref.collection('views')), count(row.ref.collection('taps'))]);
    const { title, text, link, button, active, created } = row.data();
    return { id: row.id, title, text, link, button, active: active === true, created: created?.toDate().toISOString() ?? null, views, taps };
  }));
}

module.exports = { read, picture, often, settings, set, list };
