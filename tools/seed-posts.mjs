// What the demo accounts have posted. `clip` is the number of a film on mixkit.co (Mixkit Stock Video Free License);
// it is fetched by the workflow and never kept in the repository. x and y are the middle of the 4:5 cut (0...1).
const M = '\u2063';
export const people = [
  { handle: 'ola_n', name: 'Ola Nowak', bio: 'Kawa, góry i dobre światło.', relation: 'friend', face: 'latte-photo' },
  { handle: 'michal_w', name: 'Michał Wójcik', bio: 'Miasto nocą. Warszawa.', relation: 'friend', face: 'neon' },
  { handle: 'kasia_89', name: 'Kasia', bio: 'Pies, las, aparat.', relation: 'friend', face: 'border' },
  { handle: 'krzysiek_p', name: 'Krzysiek P.', bio: 'Deska od 2009.', relation: 'invite', face: 'skate' },
  { handle: 'natalia_k', name: 'Natalia K.', bio: 'Tańczę wszędzie.', relation: 'friend', face: 'dance-court' },
  { handle: 'kuba_rides', name: 'Kuba Lis', bio: 'Fala, pies, powtórz.', relation: 'friend', face: 'golden' },
  { handle: 'zuza_je', name: 'Zuza je', bio: 'Gotuję szybciej, niż zamawiacie.', relation: 'friend', face: 'pasta' },
  { handle: 'antek_b', name: 'Antek Baran', bio: 'Barista. Poznań.', relation: 'stranger', face: 'latte-pour' },
  { handle: 'maja_kot', name: 'Maja', bio: 'Konto prowadzi kot.', relation: 'stranger', face: 'cat' },
  { handle: 'filip_up', name: 'Filip Zając', bio: 'Ścianka 4 razy w tygodniu.', relation: 'stranger', face: 'climb' },
];
export const uidOf = (handle) => `demo-${handle}`;
const all = people.map((p) => p.handle);
const but = (...out) => all.filter((h) => !out.includes(h));

export const posts = [
  // Trend: latte
  { key: 'latte-hand', by: 'ola_n', hours: 30, clip: 796, at: 0.4, length: 7, x: 0.52, caption: `Kto zrobi ładniejszą? ${M}latteart`,
    likes: ['michal_w', 'kasia_89', 'natalia_k', 'antek_b', 'maja_kot'],
    talk: [['michal_w', 'Ja to nawet mleka nie spienię'], ['zuza_je', 'Brzmi jak wyzwanie'], ['antek_b', 'Wchodzę w to', 5], ['kasia_89', 'Szklanka robi robotę']] },
  { key: 'latte-pour', by: 'antek_b', to: 'latte-hand', hours: 26, clip: 810, at: 11.5, length: 8, x: 0.52, caption: 'Rozeta z jednego ruchu.', music: ['shedreamsinblue', false],
    likes: but('antek_b'),
    talk: [['ola_n', 'Dobra, poddaję się', 6], ['michal_w', 'Jak ty to robisz??', 4], ['zuza_je', 'Oglądam piąty raz', 3], ['kasia_89', 'Gdzie jest ta kawiarnia?'], ['kuba_rides', 'Prowadzenie zasłużone'], ['maja_kot', 'Szkoda pić'], ['filip_up', 'Ręka ani drgnie']],
    reply: [[3, 'antek_b', 'Poznań, wpadaj!']] },
  { key: 'latte-steady', by: 'natalia_k', to: 'latte-hand', hours: 22, clip: 41859, at: 7.6, length: 5.4, x: 0.47, caption: 'Druga próba w życiu.',
    likes: ['ola_n', 'antek_b', 'kasia_89', 'zuza_je', 'kuba_rides', 'maja_kot'],
    talk: [['antek_b', 'Druga?! Przyjdź do mnie do pracy', 4], ['ola_n', 'Nie wierzę'], ['michal_w', 'Kubek idealny']] },
  { key: 'latte-photo', by: 'maja_kot', to: 'latte-hand', hours: 8, clip: 1736, at: 3, x: 0.5, photo: true, caption: 'Z bliska wygląda jak pióro.',
    likes: ['ola_n', 'filip_up'], talk: [['ola_n', 'Najlepszy kadr ze wszystkich'], ['krzysiek_p', 'Mrozi']] },
  // Trend: skate
  { key: 'skate', by: 'krzysiek_p', hours: 52, clip: 34382, at: 0.4, length: 6, x: 0.55, caption: `Pokażcie swój przejazd ${M}deska`, music: ['crazyglue', false],
    likes: ['michal_w', 'natalia_k', 'kuba_rides', 'filip_up', 'ola_n', 'antek_b'],
    talk: [['kuba_rides', 'Luz totalny', 3], ['filip_up', 'Który to skatepark?'], ['natalia_k', 'Koszula w pasie to podstawa']],
    reply: [[1, 'krzysiek_p', 'Ten przy rzece, wbijaj w sobotę']] },
  { key: 'skate-rolls', by: 'filip_up', to: 'skate', hours: 40, clip: 34385, at: 5, length: 7, x: 0.31, caption: 'Rolki też się liczą.',
    likes: but('filip_up', 'krzysiek_p', 'maja_kot'),
    talk: [['krzysiek_p', 'No dobra, liczą się', 5], ['natalia_k', 'To jest styl!', 3], ['kasia_89', 'Kapelusz nie spadł, szacun'], ['kuba_rides', 'Prowadzi rolkarz, świat się kończy']] },
  { key: 'skate-photo', by: 'michal_w', to: 'skate', hours: 12, clip: 1529, at: 0.2, x: 0.4, photo: true, caption: 'Ja głównie noszę.',
    likes: ['krzysiek_p', 'ola_n', 'zuza_je'], talk: [['zuza_je', 'Szczerość 10/10', 2], ['krzysiek_p', 'Nauczę cię']] },
  // Trend: dogs
  { key: 'frisbee', by: 'kasia_89', hours: 20, clip: 1557, at: 1.6, length: 6, x: 0.38, caption: `Co potrafi twój pies? ${M}psy`,
    likes: ['ola_n', 'michal_w', 'natalia_k', 'zuza_je', 'maja_kot', 'antek_b'],
    talk: [['ola_n', 'Wyżej niż ja', 4], ['maja_kot', 'Mój kot tylko otwiera oko'], ['natalia_k', 'Potrzebowałam tego dzisiaj', 3]] },
  { key: 'golden', by: 'kuba_rides', to: 'frisbee', hours: 16, clip: 1479, at: 7.8, length: 6.5, x: 0.52, caption: 'Potrafi pilnować frisbee.', music: ['letitin', false],
    likes: but('kuba_rides'),
    talk: [['kasia_89', 'Przegrałam z leżącym psem', 7], ['ola_n', 'Ten uśmiech!', 5], ['zuza_je', 'Wygrywa bez dyskusji', 2], ['michal_w', 'Zawodowiec'], ['antek_b', 'Jak ma na imię?']],
    reply: [[4, 'kuba_rides', 'Bułka']] },
  { key: 'border', by: 'ola_n', to: 'frisbee', hours: 6, clip: 1552, at: 7.9, x: 0.47, photo: true, caption: 'Rozumie słowo „spacer”.',
    likes: ['kasia_89', 'maja_kot', 'filip_up', 'kuba_rides'], talk: [['kasia_89', 'Jaki model!', 2], ['maja_kot', 'Oczy jak bursztyn']] },
  // Trend: dance
  { key: 'break', by: 'natalia_k', hours: 10, clip: 452, at: 7.2, length: 9, x: 0.52, caption: `Najlepszy ruch, na jaki cię stać ${M}taniec`, music: ['wakeup', false],
    likes: but('natalia_k', 'maja_kot'),
    talk: [['kuba_rides', 'Kręgosłup mnie boli od patrzenia', 6], ['filip_up', 'Siła w barkach konkret', 2], ['ola_n', 'Ile lat ćwiczysz?'], ['michal_w', 'Klasa']],
    reply: [[2, 'natalia_k', 'Siedem, i dalej się boję']] },
  { key: 'dance-court', by: 'zuza_je', to: 'break', hours: 3, clip: 51314, at: 7.6, length: 8, x: 0.52, caption: 'Boisko o 23:00.', music: ['swansong', false],
    likes: ['natalia_k', 'ola_n', 'michal_w', 'kasia_89'],
    talk: [['natalia_k', 'To światło!', 3], ['michal_w', 'Teledysk, nie post']] },
  { key: 'dance-smoke', by: 'maja_kot', to: 'break', hours: 2, clip: 33899, at: 3.2, length: 8, x: 0.52, caption: 'Kot patrzył z niesmakiem.',
    likes: ['natalia_k', 'zuza_je', 'kuba_rides'], talk: [['natalia_k', 'Klimat 10/10', 2], ['ola_n', 'Skąd ten dym?']], reply: [[1, 'maja_kot', 'Przypalone tosty']] },
  // Trend: dinner
  { key: 'pasta', by: 'zuza_je', hours: 46, clip: 12171, at: 0.6, length: 6, x: 0.5, y: 0.72, caption: `Obiad w pół godziny, pokażcie swój ${M}obiad`,
    likes: ['antek_b', 'michal_w', 'krzysiek_p', 'kasia_89', 'ola_n'],
    talk: [['krzysiek_p', 'Parmezanu nigdy za dużo', 3], ['antek_b', 'Wpraszam się'], ['michal_w', 'Przepis poproszę']], reply: [[2, 'zuza_je', 'Wrzucę wieczorem']] },
  { key: 'meatballs', by: 'krzysiek_p', to: 'pasta', hours: 34, clip: 3806, at: 2, length: 7, x: 0.5, caption: 'Mój bulgocze.',
    likes: ['zuza_je', 'kuba_rides', 'filip_up'], talk: [['zuza_je', 'Dźwięk byłby jeszcze lepszy', 2]] },
  { key: 'pizza', by: 'michal_w', to: 'pasta', hours: 24, clip: 42487, at: 1.1, x: 0.5, photo: true, caption: 'Dostawa: 28 minut. Liczy się.',
    likes: but('michal_w', 'antek_b'),
    talk: [['zuza_je', 'Dyskwalifikacja!', 6], ['kasia_89', 'Technicznie ma rację', 5], ['natalia_k', 'Teraz jestem głodna'], ['krzysiek_p', 'Przegrać z dostawą...']] },
  { key: 'bowl', by: 'natalia_k', to: 'pasta', hours: 11, clip: 43925, at: 13.7, x: 0.55, photo: true, caption: 'Trzy minuty i lecę na trening.',
    likes: ['ola_n', 'filip_up', 'kasia_89'], talk: [['filip_up', 'Paliwo'], ['ola_n', 'Ładna miska', 1]] },
  // Trend: climbing
  { key: 'climb', by: 'filip_up', hours: 36, clip: 50922, at: 7, length: 8, x: 0.23, caption: `Projekt z trzech tygodni. Puścił. ${M}wspinanie`,
    likes: ['krzysiek_p', 'kuba_rides', 'natalia_k', 'ola_n', 'kasia_89'], talk: [['kuba_rides', 'Nareszcie!', 3], ['krzysiek_p', 'Trudność?']], reply: [[1, 'filip_up', '7a, mój pierwszy']] },
  { key: 'rock', by: 'ola_n', to: 'climb', hours: 9, clip: 43300, at: 7.4, length: 7, x: 0.55, caption: 'A teraz na prawdziwej skale.',
    likes: ['filip_up', 'michal_w', 'kuba_rides', 'natalia_k', 'antek_b', 'zuza_je'], talk: [['filip_up', 'Szacun, ja jeszcze nie na skale', 4], ['michal_w', 'Dłonie mi się pocą'], ['antek_b', 'Jaki widok']] },
  // Ordinary posts
  { key: 'surf', by: 'kuba_rides', hours: 1, clip: 1127, at: 11.5, length: 9, x: 0.6, caption: 'Pierwsza fala dnia.', music: ['goodbyetospring', true],
    likes: ['ola_n', 'kasia_89', 'natalia_k', 'michal_w', 'filip_up', 'antek_b'],
    talk: [['ola_n', 'Zabierz mnie ze sobą', 4], ['kasia_89', 'Pusto, sama przyjemność', 3], ['filip_up', 'Zimna woda?'], ['zuza_je', 'Ja w tym czasie spałam']],
    reply: [[2, 'kuba_rides', '14 stopni, da się przeżyć']] },
  { key: 'neon', by: 'michal_w', hours: 5, clip: 4447, at: 6, x: 0.62, photo: true, caption: `Osaka, 1:40 w nocy. ${M}miasto`,
    likes: ['natalia_k', 'zuza_je', 'ola_n', 'maja_kot'], talk: [['zuza_je', 'A co jadłeś?'], ['natalia_k', 'Kolory!', 2]], reply: [[0, 'michal_w', 'Trzy razy ramen']] },
  { key: 'cat', by: 'maja_kot', hours: 14, clip: 22732, at: 0.6, length: 5, x: 0.42, caption: 'Widzi cię.',
    likes: but('maja_kot'), talk: [['kasia_89', 'Szef wszystkich szefów', 6], ['ola_n', 'Już oddaję kanapkę', 4], ['kuba_rides', 'Bułka się boi'], ['antek_b', 'Te kolory!']] },
  { key: 'rain', by: 'antek_b', hours: 29, clip: 2846, at: 8.5, x: 0.38, photo: true, caption: 'Czerwone. I tak nigdzie się nie spieszę.',
    likes: ['ola_n', 'michal_w', 'natalia_k'], talk: [['ola_n', 'Najlepsza pogoda na kawę', 2]] },
  { key: 'ball', by: 'krzysiek_p', hours: 58, clip: 744, at: 0.6, length: 8, x: 0.5, caption: 'Kto na boisko o 18?',
    likes: ['filip_up', 'kuba_rides'], talk: [['kuba_rides', 'Będę', 1], ['filip_up', 'Bierz dwie piłki']] },
];
