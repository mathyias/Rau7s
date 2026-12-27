// What the demo accounts have posted. `clip` is the number of a film on mixkit.co (Mixkit Stock Video Free License);
// it is fetched by the workflow and never kept in the repository. x and y are the middle of the 4:5 cut (0...1).
const M = '\u2063';
export const people = [
  { handle: 'liv_north', name: 'Liv North', bio: 'Coffee, mountains, good light.', relation: 'friend', face: 'rock' },
  { handle: 'marcus_w', name: 'Marcus Webb', bio: 'Cities after dark.', relation: 'friend', face: 'neon' },
  { handle: 'katie_89', name: 'Katie', bio: 'Dog, forest, camera.', relation: 'friend', face: 'frisbee' },
  { handle: 'chris_p', name: 'Chris P.', bio: 'On a board since 2009.', relation: 'invite', face: 'skate' },
  { handle: 'nat_moves', name: 'Nat Kim', bio: 'I dance everywhere.', relation: 'friend', face: 'break' },
  { handle: 'jake_rides', name: 'Jake Fox', bio: 'Surf, dog, repeat.', relation: 'friend', face: 'golden' },
  { handle: 'suzie_eats', name: 'Suzie eats', bio: 'I cook faster than you order.', relation: 'friend', face: 'pasta' },
  { handle: 'theo_brews', name: 'Theo Baker', bio: 'Barista. Portland.', relation: 'stranger', face: 'latte-pour' },
  { handle: 'maya_cat', name: 'Maya', bio: 'Run by the cat.', relation: 'stranger', face: 'cat' },
  { handle: 'finn_up', name: 'Finn Hayes', bio: 'Climbing gym 4x a week.', relation: 'stranger', face: 'climb' },
];
export const uidOf = (handle) => `demo-${handle}`;
const all = people.map((p) => p.handle);
const but = (...out) => all.filter((h) => !out.includes(h));

export const posts = [
  // Trend: latte
  { key: 'latte-hand', by: 'liv_north', hours: 30, clip: 796, at: 0.4, length: 7, x: 0.52, caption: `Who can pour a better one? ${M}latteart`,
    likes: ['marcus_w', 'katie_89', 'nat_moves', 'theo_brews', 'maya_cat'],
    talk: [['marcus_w', 'I can\'t even froth milk'], ['suzie_eats', 'Sounds like a challenge'], ['theo_brews', 'I\'m in', 5], ['katie_89', 'The glass makes it']] },
  { key: 'latte-pour', by: 'theo_brews', to: 'latte-hand', hours: 26, clip: 810, at: 11.5, length: 8, x: 0.52, caption: 'One pour. No retakes.', music: ['shedreamsinblue', false],
    likes: but('theo_brews'),
    talk: [['liv_north', 'OK, I give up', 6], ['marcus_w', 'How do you do that??', 4], ['suzie_eats', 'Watching this for the fifth time', 3], ['katie_89', 'Where is this café?'], ['jake_rides', 'Deserved the top spot'], ['maya_cat', 'Too pretty to drink'], ['finn_up', 'That hand never shakes']],
    reply: [[3, 'theo_brews', 'Portland, come by!']] },
  { key: 'latte-steady', by: 'nat_moves', to: 'latte-hand', hours: 22, clip: 41859, at: 7.6, length: 5.4, x: 0.47, caption: 'Second try ever.',
    likes: ['liv_north', 'theo_brews', 'katie_89', 'suzie_eats', 'jake_rides', 'maya_cat'],
    talk: [['theo_brews', 'Second?! Come work with me', 4], ['liv_north', 'I don\'t believe you'], ['marcus_w', 'That mug though']] },
  { key: 'latte-photo', by: 'maya_cat', to: 'latte-hand', hours: 8, clip: 1736, at: 3, x: 0.5, photo: true, caption: 'Up close it looks like a feather.',
    likes: ['liv_north', 'finn_up'], talk: [['liv_north', 'Best shot of them all'], ['chris_p', 'Hypnotising']] },
  // Trend: skate
  { key: 'skate', by: 'chris_p', hours: 52, clip: 34382, at: 0.4, length: 6, x: 0.55, caption: `Show me your best trick ${M}skate`, music: ['crazyglue', false],
    likes: ['marcus_w', 'nat_moves', 'jake_rides', 'finn_up', 'liv_north', 'theo_brews'],
    talk: [['jake_rides', 'So effortless', 3], ['finn_up', 'Which skatepark is this?'], ['nat_moves', 'The shirt round the waist is essential']],
    reply: [[1, 'chris_p', 'The one by the river, come on Saturday']] },
  { key: 'skate-rolls', by: 'finn_up', to: 'skate', hours: 40, clip: 34385, at: 5, length: 7, x: 0.31, caption: 'Skates count too.',
    likes: but('finn_up', 'chris_p', 'maya_cat'),
    talk: [['chris_p', 'Fine, they count', 5], ['nat_moves', 'Now that\'s style!', 3], ['katie_89', 'The hat stayed on, respect'], ['jake_rides', 'A rollerblader in first, the world is ending']] },
  { key: 'skate-photo', by: 'marcus_w', to: 'skate', hours: 12, clip: 1529, at: 0.2, x: 0.4, photo: true, caption: 'Mostly I just carry it.',
    likes: ['chris_p', 'liv_north', 'suzie_eats'], talk: [['suzie_eats', 'Honesty 10/10', 2], ['chris_p', 'I\'ll teach you']] },
  // Trend: dogs
  { key: 'frisbee', by: 'katie_89', hours: 20, clip: 1557, at: 1.6, length: 6, x: 0.38, caption: `What can your dog do? ${M}dogs`,
    likes: ['liv_north', 'marcus_w', 'nat_moves', 'suzie_eats', 'maya_cat', 'theo_brews'],
    talk: [['liv_north', 'Jumps higher than me', 4], ['maya_cat', 'My cat just opens one eye'], ['nat_moves', 'I needed this today', 3]] },
  { key: 'golden', by: 'jake_rides', to: 'frisbee', hours: 16, clip: 1479, at: 7.8, length: 6.5, x: 0.52, caption: 'Can guard a frisbee.', music: ['letitin', false],
    likes: but('jake_rides'),
    talk: [['katie_89', 'I lost to a dog lying down', 7], ['liv_north', 'That smile!', 5], ['suzie_eats', 'Wins, no debate', 2], ['marcus_w', 'A professional'], ['theo_brews', 'What\'s the name?']],
    reply: [[4, 'jake_rides', 'Biscuit']] },
  { key: 'border', by: 'liv_north', to: 'frisbee', hours: 6, clip: 1552, at: 7.9, x: 0.47, photo: true, caption: 'Knows the word "walk".',
    likes: ['katie_89', 'maya_cat', 'finn_up', 'jake_rides'], talk: [['katie_89', 'What a model!', 2], ['maya_cat', 'Eyes like amber']] },
  // Trend: dance
  { key: 'break', by: 'nat_moves', hours: 10, clip: 452, at: 7.2, length: 9, x: 0.52, caption: `Your best move, go ${M}dance`, music: ['wakeup', false],
    likes: but('nat_moves', 'maya_cat'),
    talk: [['jake_rides', 'My back hurts from watching', 6], ['finn_up', 'Serious shoulder strength', 2], ['liv_north', 'How long have you been training?'], ['marcus_w', 'Class']],
    reply: [[2, 'nat_moves', 'Seven years, still scared']] },
  { key: 'dance-court', by: 'suzie_eats', to: 'break', hours: 3, clip: 51314, at: 7.6, length: 8, x: 0.52, caption: 'The court at 11 pm.', music: ['swansong', false],
    likes: ['nat_moves', 'liv_north', 'marcus_w', 'katie_89'],
    talk: [['nat_moves', 'That light!', 3], ['marcus_w', 'That\'s a music video, not a post']] },
  { key: 'dance-smoke', by: 'maya_cat', to: 'break', hours: 2, clip: 33899, at: 3.2, length: 8, x: 0.52, caption: 'The cat was not impressed.',
    likes: ['nat_moves', 'suzie_eats', 'jake_rides'], talk: [['nat_moves', 'Mood 10/10', 2], ['liv_north', 'Where\'s the smoke from?']], reply: [[1, 'maya_cat', 'Burnt toast']] },
  // Trend: dinner
  { key: 'pasta', by: 'suzie_eats', hours: 46, clip: 12171, at: 0.6, length: 6, x: 0.5, y: 0.72, caption: `Dinner in 30 minutes, show me yours ${M}dinner`,
    likes: ['theo_brews', 'marcus_w', 'chris_p', 'katie_89', 'liv_north'],
    talk: [['chris_p', 'Never too much parmesan', 3], ['theo_brews', 'Inviting myself over'], ['marcus_w', 'Recipe please']], reply: [[2, 'suzie_eats', 'Posting it tonight']] },
  { key: 'meatballs', by: 'chris_p', to: 'pasta', hours: 34, clip: 3806, at: 2, length: 7, x: 0.5, caption: 'Mine bubbles.',
    likes: ['suzie_eats', 'jake_rides', 'finn_up'], talk: [['suzie_eats', 'I can almost hear it', 2]] },
  { key: 'pizza', by: 'marcus_w', to: 'pasta', hours: 24, clip: 42487, at: 1.1, x: 0.5, photo: true, caption: 'Delivery: 28 minutes. It counts.',
    likes: but('marcus_w', 'theo_brews'),
    talk: [['suzie_eats', 'Disqualified!', 6], ['katie_89', 'Technically correct', 5], ['nat_moves', 'Now I\'m hungry'], ['chris_p', 'Losing to a delivery...']] },
  { key: 'bowl', by: 'nat_moves', to: 'pasta', hours: 11, clip: 43925, at: 13.7, x: 0.55, photo: true, caption: 'Three minutes and off to training.',
    likes: ['liv_north', 'finn_up', 'katie_89'], talk: [['finn_up', 'Fuel'], ['liv_north', 'Lovely bowl', 1]] },
  // Trend: climbing
  { key: 'climb', by: 'finn_up', hours: 36, clip: 50922, at: 7, length: 8, x: 0.23, caption: `Three weeks on this one. Finally sent it. ${M}climbing`,
    likes: ['chris_p', 'jake_rides', 'nat_moves', 'liv_north', 'katie_89'], talk: [['jake_rides', 'At last!', 3], ['chris_p', 'What grade?']], reply: [[1, 'finn_up', '5.11d, my first']] },
  { key: 'rock', by: 'liv_north', to: 'climb', hours: 9, clip: 43300, at: 7.4, length: 7, x: 0.55, caption: 'Now on real rock.',
    likes: ['finn_up', 'marcus_w', 'jake_rides', 'nat_moves', 'theo_brews', 'suzie_eats'], talk: [['finn_up', 'Respect, I\'m still indoors', 4], ['marcus_w', 'My palms are sweating'], ['theo_brews', 'What a view']] },
  // Ordinary posts
  { key: 'surf', by: 'jake_rides', hours: 1, clip: 1127, at: 11.5, length: 9, x: 0.6, caption: 'First wave of the day.', music: ['goodbyetospring', true],
    likes: ['liv_north', 'katie_89', 'nat_moves', 'marcus_w', 'finn_up', 'theo_brews'],
    talk: [['liv_north', 'Take me with you', 4], ['katie_89', 'Empty line-up, pure joy', 3], ['finn_up', 'Cold water?'], ['suzie_eats', 'I was asleep at that hour']],
    reply: [[2, 'jake_rides', '57 degrees, survivable']] },
  { key: 'neon', by: 'marcus_w', hours: 5, clip: 4447, at: 6, x: 0.62, photo: true, caption: `Osaka, 1:40 am. ${M}citynights`,
    likes: ['nat_moves', 'suzie_eats', 'liv_north', 'maya_cat'], talk: [['suzie_eats', 'What did you eat?'], ['nat_moves', 'The colours!', 2]], reply: [[0, 'marcus_w', 'Ramen, three times']] },
  { key: 'cat', by: 'maya_cat', hours: 14, clip: 22732, at: 0.6, length: 5, x: 0.42, caption: 'It sees you.',
    likes: but('maya_cat'), talk: [['katie_89', 'Boss of all bosses', 6], ['liv_north', 'OK, take my sandwich', 4], ['jake_rides', 'Biscuit is scared'], ['theo_brews', 'Those colours!']] },
  { key: 'rain', by: 'theo_brews', hours: 29, clip: 2846, at: 8.5, x: 0.38, photo: true, caption: 'Red light. I\'m in no hurry anyway.',
    likes: ['liv_north', 'marcus_w', 'nat_moves'], talk: [['liv_north', 'Perfect weather for coffee', 2]] },
  { key: 'ball', by: 'chris_p', hours: 58, clip: 744, at: 0.6, length: 8, x: 0.5, caption: 'Court at 6, who\'s in?',
    likes: ['finn_up', 'jake_rides'], talk: [['jake_rides', 'I\'m there', 1], ['finn_up', 'Bring two balls']] },
];

export const drops = [
  { key: 'd-latte', by: 'theo_brews', hours: 0.4, clip: 810, at: 0.3, length: 8, x: 0.5, caption: 'First one today.' },
  { key: 'd-latte-done', by: 'theo_brews', hours: 0.3, clip: 810, at: 31, x: 0.45, photo: true, caption: 'Too good to drink.' },
  { key: 'd-dance', by: 'nat_moves', hours: 1.2, clip: 452, at: 27, length: 8, x: 0.62, caption: 'Warm-up. Kind of.', music: ['wakeup', false] },
  { key: 'd-dance-photo', by: 'nat_moves', hours: 1, clip: 452, at: 37.4, x: 0.35, photo: true, caption: 'Did you see that?' },
  { key: 'd-dog', by: 'katie_89', hours: 3, clip: 1552, at: 18, x: 0.45, photo: true, caption: 'He heard the word "park".' },
  { key: 'd-frisbee', by: 'katie_89', hours: 2.5, clip: 1557, at: 7, length: 6, x: 0.42, caption: '' },
  { key: 'd-cat', by: 'maya_cat', hours: 6, clip: 22732, at: 5.5, length: 6, x: 0.42, caption: 'And gone.' },
  { key: 'd-skate', by: 'marcus_w', hours: 9, clip: 1529, at: 33, x: 0.25, photo: true, caption: 'Saturday.' },
  { key: 'd-meatballs', by: 'suzie_eats', hours: 14, clip: 3806, at: 9, length: 6, x: 0.5, caption: 'Round two.', music: ['letitin', false] },
  { key: 'd-rock', by: 'liv_north', hours: 19, clip: 43300, at: 11, x: 0.55, photo: true, caption: 'Do not look down.' },
  { key: 'd-surf', by: 'jake_rides', hours: 21, friends: true, clip: 1127, at: 1, length: 7, x: 0.45, caption: 'Friends only: the secret spot.' },
];
