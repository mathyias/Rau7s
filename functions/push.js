// What somebody wants to be told on the screen of their phone, as set in the app (users/{uid}/settings/push). The list
// of notifications in the app always gets everything; only the push message follows these choices. Nothing set: all on.
const KIND = {
  message: 'messages', request: 'requests', comment: 'comments', reply: 'replies', mention: 'mentions', like: 'likes',
  challenge: 'challenge', takeover: 'takeover', invite: 'invites', accepted: 'accepted', friendpost: 'friendposts',
};
// "Only from friends" is about what anybody can do under a post. A message or an invitation has settings of its own.
const OPEN = new Set(['comments', 'replies', 'mentions', 'likes']);

function minutesIn(zone, now) {
  const parts = (timeZone) => new Intl.DateTimeFormat('en-GB', { timeZone, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).formatToParts(now);
  let found;
  try { found = parts(zone || 'UTC'); } catch { found = parts('UTC'); }
  const number = (type) => Number(found.find((part) => part.type === type).value);
  return number('hour') * 60 + number('minute');
}

function quiet(choices, now) {
  if (!choices.quiet) return false;
  const { from = 1320, to = 480 } = choices;
  if (from === to) return false;
  const time = minutesIn(choices.zone, now);
  // Most nights go over midnight.
  return from < to ? time >= from && time < to : time >= from || time < to;
}

// isFriend is asked only when it matters: it costs a read.
async function allows(choices, type, isFriend, now = new Date()) {
  if (!choices) return true;
  const kind = KIND[type];
  if (kind && (choices.off ?? []).includes(kind)) return false;
  if (choices.paused && choices.paused.toMillis() > now.getTime()) return false;
  if (quiet(choices, now)) return false;
  if (choices.friendsOnly && OPEN.has(kind)) return await isFriend();
  return true;
}

module.exports = { allows, quiet };
