// node Tests/Firebase/push.cjs: which push messages the choices of a person let through.
const assert = require('node:assert');
const { allows } = require('../../functions/push');

const yes = async () => true, no = async () => false;
const at = (time) => new Date(`2027-01-15T${time}:00Z`);

(async () => {
  assert(await allows(undefined, 'like', no));
  const base = { off: ['likes'], friendsOnly: false, quiet: false, from: 1320, to: 480, zone: 'Europe/Warsaw', paused: null };
  assert(!await allows(base, 'like', yes));
  assert(await allows(base, 'comment', no));
  assert(await allows(base, 'somethingnew', no));

  const friends = { ...base, off: [], friendsOnly: true };
  assert(!await allows(friends, 'comment', no) && await allows(friends, 'comment', yes));
  assert(await allows(friends, 'message', no) && await allows(friends, 'challenge', no));

  // Ten in the evening to eight in the morning, in the time of the person: Warsaw is an hour ahead of UTC in winter.
  const night = { ...base, off: [], quiet: true };
  assert(await allows(night, 'message', yes, at('20:59')));
  assert(!await allows(night, 'message', yes, at('21:00')));
  assert(!await allows(night, 'message', yes, at('02:00')));
  assert(!await allows(night, 'message', yes, at('06:59')));
  assert(await allows(night, 'message', yes, at('07:00')));
  assert(!await allows({ ...night, from: 600, to: 660 }, 'like', yes, at('09:30')));
  assert(await allows({ ...night, zone: 'No/Where' }, 'like', yes, at('21:30')));

  const paused = { ...base, off: [], paused: { toMillis: () => at('12:00').getTime() } };
  assert(!await allows(paused, 'message', yes, at('11:00')) && await allows(paused, 'message', yes, at('13:00')));
  console.log('push choices passed');
})().catch((error) => { console.error(error); process.exit(1); });
