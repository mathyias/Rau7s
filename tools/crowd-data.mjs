// A hundred demo accounts to look around in: who they are and what they say. The pictures are in crowd-photos.json
// (numbers of clips, one still of each), the films are cut from the clips below (all mixkit.co, Mixkit Stock Video Free License).
const M = '\u2063';
export const themes = {
  city: { tags: ['citynights', 'streets', 'rooftop'], says: ['Took the long way home.', 'This corner, every single evening.', 'Lost on purpose.', 'The city before everyone wakes up.', 'Six flights of stairs for this.', 'New street, same coffee order.', 'Nobody looks up here. You should.', 'Rain makes it better.', 'One more block.', 'Found the quiet side.'],
    talk: ['Where is this?', 'I walk past there every day!', 'Adding this to my list', 'The light!!', 'Looks like a film still', 'I miss this city'] },
  night: { tags: ['citynights', 'afterdark'], says: ['2 am and wide awake.', 'Lights on, phone off. Almost.', 'It only looks like this for ten minutes.', 'No filter needed after midnight.', 'We said one drink.', 'The good part of the day.', 'Last train missed. Worth it.', 'Neon does all the work.'],
    talk: ['Go to sleep 😂', 'What a shot', 'I was there!!', 'Colours are insane', 'Take me next time'] },
  food: { tags: ['dinner', 'homemade', 'eatlocal'], says: ['Made it myself. Mostly.', 'Do not ask about the calories.', 'Grandma approved.', 'Leftovers, but make it nice.', 'Tell me this is not beautiful.', 'Ten minutes, one pan.', 'I only came for the bread.', 'Rate my plate.', 'Dinner for one, portion for three.', 'Recipe if you ask nicely.'],
    talk: ['Recipe please!', 'I am so hungry now', 'Save me a plate', 'That looks unreal', 'Needs more garlic', '10/10', 'On my way'] },
  sweets: { tags: ['dessert', 'homemade'], says: ['It did not survive the evening.', 'Baked at midnight, no regrets.', 'Third attempt. Finally.', 'Breakfast, technically.', 'Too pretty to cut. We cut it.', 'The corner piece is mine.', 'Sugar first, questions later.'],
    talk: ['I need this', 'Can you ship it?', 'Corner piece or nothing', 'How is that even real', 'Who do I call for a slice'] },
  coffee: { tags: ['latteart', 'coffeetime'], says: ['Do not talk to me yet.', 'Second one. It is 9 am.', 'New place on the corner. Go.', 'Monday, handled.', 'Slow morning, finally.', 'Same table, same cup.', 'Black, like my inbox.'],
    talk: ['Which café?', 'I need two of those', 'Best part of the day', 'Decaf people, explain yourselves', 'Looks perfect'] },
  dog: { tags: ['dogs', 'goodboy'], says: ['He heard the fridge open.', 'Employee of the month.', 'We do not sit. We wait.', 'Someone rolled in something.', 'Will work for cheese.', 'This is my side of the sofa now.', 'Walk number four.', 'Judge me all you want.'],
    talk: ['What a face!', 'Name please!!', 'I would die for this dog', 'So serious 😂', 'Give him everything he wants', 'Best boy'] },
  cat: { tags: ['cats', 'boss'], says: ['She allowed one photo.', 'I pay rent, she owns the place.', 'It was already broken when I got here.', '3 am. Every night.', 'Do not touch the belly.', 'The box was for me, apparently.', 'Plotting.'],
    talk: ['The look 😂', 'Boss', 'Mine does exactly this', 'You are the staff', 'That is a trap'] },
  sea: { tags: ['sealife', 'summerforever', 'waves'], says: ['Salt in everything. Worth it.', 'Out of office.', 'The water was freezing. I said it was fine.', 'Low tide, high spirits.', 'Six in the morning, nobody here.', 'I could stay.', 'Sand will be in my car until March.', 'Last swim of the year. Probably.'],
    talk: ['Take me with you', 'How cold?', 'I can hear this photo', 'Jealous', 'Where is that??', 'Not a cloud!'] },
  mountain: { tags: ['mountains', 'hiking', 'summit'], says: ['Four hours up, five minutes of silence.', 'My legs are not speaking to me.', 'Clouds below us.', 'We took a wrong turn. Best turn.', 'Worth the 4 am alarm.', 'No signal. Perfect.', 'The sandwich tastes better up here.'],
    talk: ['Which trail is this?', 'My knees hurt just looking', 'Incredible', 'Add me to the next one', 'What a view', 'Respect'] },
  forest: { tags: ['forest', 'quiet'], says: ['Went in stressed, came out muddy.', 'It smells like rain and moss.', 'No plan, just trees.', 'Left my phone in the pocket. Mostly.', 'Somebody has to count the trees.', 'The good kind of quiet.'],
    talk: ['So calm', 'I need a day like this', 'Fairy tale', 'Any mushrooms?', 'The light through the trees!'] },
  gym: { tags: ['training', 'nodaysoff'], says: ['Showed up. That was the hard part.', 'New personal best. Tiny, but new.', 'Leg day claims another one.', 'Coach said one more. Coach lied.', 'Six months in.', 'Rest day starts tomorrow. Again.', 'Do it tired.'],
    talk: ['Beast', 'What is your routine?', 'Keep going!', 'Proud of you', 'I ate cake while watching this', 'Form check: perfect'] },
  car: { tags: ['cars', 'roadtrip'], says: ['Washed it. It rained.', 'Older than me, starts every time. Almost.', 'No destination, full tank.', 'She is loud and I love her.', 'Sunday drive.', 'Found it in a barn. Kidding. Or am I.', 'Windows down.'],
    talk: ['What year?', 'Sell it to me', 'The colour!!', 'That sound though', 'Dream car', 'Clean!'] },
  music: { tags: ['newmusic', 'livesession'], says: ['Four chords and a lot of hope.', 'Neighbours love me. I think.', 'First take. Kept it.', 'New strings, same three songs.', 'Rehearsal ran until 1 am.', 'Writing something. Do not ask yet.', 'Sound check, nobody checked.'],
    talk: ['Drop the full song!', 'When is the gig?', 'Goosebumps', 'Teach me', 'On repeat', 'Need this in my playlist'] },
  art: { tags: ['artwork', 'inprogress'], says: ['Still wet. Do not touch.', 'I will call it finished when it dries.', 'Paint on everything except the canvas.', 'Day 12.', 'I meant to do that.', 'Yellow was a mistake. A good one.', 'Messy desk, clear head.'],
    talk: ['Do you sell these?', 'The colours', 'I would hang this', 'How long did it take?', 'Obsessed', 'Show the finished one!'] },
  travel: { tags: ['travel', 'wander', 'summerforever'], says: ['Day one. Already lost.', 'Packed for the wrong weather.', 'I speak three words of the language. Going great.', 'Window seat, always.', 'Somewhere between here and there.', 'We were supposed to stay two days.', 'No map, good shoes.'],
    talk: ['Where to next?', 'Send a postcard', 'I was there last year!', 'So jealous', 'Any tips for the food?', 'Take me in your suitcase'] },
  fashion: { tags: ['ootd', 'thrifted'], says: ['Thrifted. All of it.', 'Dressed up for the supermarket.', 'My sister wants it back.', 'Black goes with black.', 'Ironed? Never heard of it.', 'Five minutes before leaving.', 'Comfort won today.'],
    talk: ['Where is that from??', 'The fit!', 'You look amazing', 'Need those shoes', 'Yes yes yes', 'Stealing this look'] },
  flowers: { tags: ['garden', 'flowers'], says: ['They finally opened.', 'Forgot to water them for a week. They forgave me.', 'From the balcony, floor five.', 'Bought them for myself.', 'April, are you there?', 'My whole personality in one vase.'],
    talk: ['So pretty', 'Mine always die', 'What are these called?', 'Smells good from here', 'The colours!'] },
};
export const always = ['❤️', '🔥🔥🔥', 'Love this', 'Wow', 'No way', '😂😂', 'This made my day', 'Again please', 'Unreal', 'Ok this wins', 'I showed this to everyone at work', 'Need more of this', 'How do you do that?', 'Instant save', 'Not me watching this ten times', 'Best thing I saw today', 'Hard agree', 'Can\'t beat that'];
export const back = ['Thank you!!', 'Haha, thanks', 'Any time', 'Next week, promise', 'It took forever', 'You should try it', '❤️', 'Coming soon', 'Long story'];
export const answers = ['Mine.', 'Hold my drink.', 'You asked for it.', 'Is it too late to join?', 'Beat this.', 'I think I just won.', 'Not even trying.', 'Ok, my turn.', 'Challenge accepted.', 'Second place is fine too.', 'My version.', 'Sorry in advance.'];
export const dares = { city: 'Show me your street', night: 'Best thing you saw after midnight', food: 'What is on your plate right now?', sweets: 'Show me your best bake', coffee: 'Your coffee, right now', dog: 'Cutest dog wins', cat: 'Whose cat is the worst?', sea: 'Best beach photo, go', mountain: 'Highest place you have been', forest: 'Take me for a walk', gym: 'Show me your workout', car: 'What do you drive?', music: 'Play me something', art: 'Show me what you made', travel: 'Best view of your year', fashion: 'Today\'s outfit, no changing', flowers: 'Show me your garden' };
export const bios = { city: ['Walking everywhere.', 'Concrete and sunsets.'], night: ['Awake when you are not.', 'Night shift eyes.'], food: ['I cook, you do the dishes.', 'Always hungry.'], sweets: ['Butter is a food group.'], coffee: ['Three cups in.', 'Barista on weekends.'], dog: ['Two dogs, one sofa.', 'Dog\'s personal assistant.'], cat: ['Cat staff.'], sea: ['Salt water person.', 'Always looking for the beach.'], mountain: ['Up is the only way.', 'Weekends above the clouds.'], forest: ['Trees > people.'], gym: ['Stronger than yesterday.', 'Coach. Sometimes tired.'], car: ['Old cars, new problems.'], music: ['Loud neighbour.', 'Guitar, voice, coffee.'], art: ['Paint under my nails.', 'Making a mess, daily.'], travel: ['Somewhere else.', '41 countries, 0 plans.'], fashion: ['Second hand, first choice.'], flowers: ['Plant parent of 38.'] };
// name | handle | theme | p = private account, n = no profile picture, q = only looks, posts nothing
export const people = `Mia Torres|mia.torres|city|
Leo Park|leopark|night|
Emma Wright|emma_wrightt|food|
Noah Bennett|noahbenn|car|
Sofia Marin|sofi.marin|travel|
Lucas Meyer|lucasm|mountain|
Olivia Hart|oliviahart_|fashion|
Ethan Cole|ethan.cole|gym|
Ava Lindqvist|avalind|forest|
Mateo Cruz|mateo.cruz|sea|
Isla Murray|islamurray|flowers|
Ben Adler|ben_adler|music|
Chloe Durand|chloe.d|coffee|
Oscar Nilsson|oscarn|music|
Zoe Kim|zoekim|art|
Hugo Laurent|hugo.lrt|food|
Lily Evans|lily.e|dog|
Max Weber|maxweberr|car|
Nora Berg|nora.berg|mountain|
Kai Tanaka|kaitanaka|night|
Ella Novak|ellanovak|sweets|
Dan Foster|dan_foster|gym|
Ruby Shaw|rubyshaw|cat|
Tom Hughes|tomhughes|city|
Ines Costa|ines.costa|sea|
Felix Braun|felixb|music|
Grace Lee|gracelee_|flowers|
Jonas Holm|jonas.holm|forest|
Amira Haddad|amira.h|food|
Ryan Brooks|ryanbrooks|gym|
Julia Romano|juliaromano|travel|
Sam Carter|samcarter_|dog|
Lena Fischer|lena.fischer|art|
Diego Vega|diegovega|sea|
Hannah Moss|hannahmoss|coffee|
Victor Lang|victor.lang|car|
Alice Moreau|alicemoreau|fashion|
Owen Price|owenprice|mountain|
Yuki Sato|yuki.sato|cat|
Marta Silva|marta.silva|city|
Aaron Blake|aaron_blake|gym|
Clara Jensen|clarajensen|sweets|
Nico Ferri|nicoferri|night|
Poppy Ward|poppyward|flowers|
Adam Reyes|adamreyes|music|
Freya Olsen|freya.olsen|forest|
Liam Doyle|liamdoyle|dog|
Elena Petrova|elena.p|art|
Jack Turner|jackturner_|dog|
Maya Singh|maya.singh|travel|
Theo Martin|theo.martin|coffee|
Rosa Alvarez|rosa_alvarez|food|
Finn Walsh|finnwalsh|sea|
Iris Clark|irisclark|fashion|
Milo Hansen|milohansen|car|
Sara Lind|saralind|cat|
Caleb Stone|calebstone|mountain|
Naomi Fox|naomifox|night|
Erik Dahl|erik.dahl|city|
Luna Rossi|lunarossi|sweets|
Paul Becker|paulbecker|gym|p
Anya Volkova|anya.v|art|p
Joel Murphy|joelmurphy|music|p
Bianca Neri|bianca.neri|fashion|p
Tyler Hunt|tylerhunt|car|p
Kira Novak|kira.novak|dog|p
Simon Wolf|simonwolf|forest|p
Daisy Hill|daisyhill|flowers|p
Omar Farah|omarfarah|travel|p
Eva Klein|evaklein|coffee|p
Ruben Gil|rubengil|food|n
Megan Ross|meganross|food|n
Alex Kane|alexkane|night|n
Tessa Moon|tessamoon|cat|n
Peter Dunn|peterdunn|sea|n
Holly Grant|hollygrant|sweets|n
Marco Bellini|marcobellini|city|n
Wren Ellis|wrenellis|forest|n
Isaac Ford|isaacford|mountain|n
Linda West|lindawest|travel|n
Nina Scholz|ninascholz|city|q
Gabe Torres|gabetorres|car|q
Hailey Burns|haileyburns|fashion|q
Viktor Holt|viktorholt|music|q
June Parker|juneparker|flowers|q
Rafa Ortiz|rafaortiz|sea|q
Stella Quinn|stellaquinn|art|q
Dean Miles|deanmiles|gym|q
Cora Finch|corafinch|dog|q
Tim Becker|timbecker|night|q
Lara Croiset|laracroiset|travel|
Sean O'Hara|seanohara|music|
Vera Popov|verapopov|flowers|
Andre Santos|andresantos|gym|
Gemma Reed|gemmareed|food|
Louis Petit|louispetit|coffee|
Skye Marsh|skyemarsh|mountain|
Toby Lane|tobylane|dog|
Mina Cho|minacho|fashion|
Kurt Vogel|kurtvogel|sea|`.split('\n').map((row) => {
  const [name, handle, theme, kind] = row.split('|');
  return { name, handle, theme, kind };
});
// clip, start, seconds, middle of the cut, theme
export const films = [[796, 9, 7, 0.5, 'coffee'], [810, 18, 8, 0.5, 'coffee'], [41859, 1, 6, 0.47, 'coffee'], [34382, 7, 6, 0.5, 'city'], [34385, 0.5, 7, 0.35, 'city'],
  [1557, 0.2, 7, 0.35, 'dog'], [1479, 0.4, 7, 0.5, 'dog'], [1552, 9, 7, 0.45, 'dog'], [452, 14, 9, 0.5, 'gym'], [452, 1, 8, 0.5, 'gym'], [51314, 0.3, 7, 0.55, 'night'], [33899, 12, 8, 0.5, 'night'],
  [33899, 21, 7, 0.5, 'music'], [12171, 6, 5, 0.5, 'food'], [3806, 0.5, 7, 0.5, 'food'], [50922, 0.5, 8, 0.3, 'gym'], [43300, 0.5, 7, 0.58, 'mountain'], [43300, 13, 6, 0.5, 'mountain'],
  [1127, 1, 9, 0.45, 'sea'], [4447, 0.5, 7, 0.4, 'night'], [22732, 0.2, 6, 0.42, 'cat'], [2846, 0.5, 7, 0.4, 'city'], [744, 8, 7, 0.5, 'gym'], [1529, 20, 7, 0.5, 'city'],
  [4053, 0.3, 7, 0.5, 'travel'],
  [4056, 0.3, 7, 0.4, 'travel'],
  [4015, 0.3, 7, 0.5, 'travel'],
  [4099, 0.3, 7, 0.5, 'night'],
  [4097, 0.3, 7, 0.5, 'night'],
  [4064, 0.3, 7, 0.5, 'night'],
  [1210, 0.3, 7, 0.3, 'dog'],
  [1212, 0.3, 7, 0.6, 'dog'],
  [4103, 0.3, 7, 0.5, 'cat'],
  [4102, 0.3, 7, 0.4, 'cat'],
  [42909, 0.3, 7, 0.4, 'food'],
  [42911, 0.3, 7, 0.6, 'food'],
  [42921, 0.3, 7, 0.4, 'music'],
  [4000, 0.3, 7, 0.5, 'city'],
  [4086, 0.3, 7, 0.5, 'city'],
  [4067, 0.3, 7, 0.5, 'city'],
  [4040, 0.3, 7, 0.5, 'mountain'],
  [4018, 0.3, 7, 0.6, 'mountain'],
  [4088, 0.3, 7, 0.5, 'flowers'],
  [1168, 0.3, 7, 0.4, 'flowers'],
  [1163, 0.3, 7, 0.5, 'sea'],
  [4078, 0.3, 7, 0.5, 'sea'],
  [4034, 0.3, 7, 0.5, 'forest'],
  [1243, 0.3, 7, 0.5, 'forest'],
  [4041, 0.3, 7, 0.6, 'car']]
  .map(([clip, at, length, x, theme], n) => ({ key: `film${n}`, clip, at, length, x, theme }));
export const mark = (text, tag) => (tag ? `${text} ${M}${tag}` : text);
