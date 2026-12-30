#!/usr/bin/env python3
"""Fetches the songs a post can carry and writes them to Trendy/Music.

Only music its authors give to everyone, for any use: Creative Commons Attribution or CC0. The licence of every song is
read from its page before anything is taken; the first kind asks for the name, the licence and a note of changes, and
the app shows them (About). Whole songs with words are by Josh Woodward (times of the words from lrclib.net); of the
rest, from archive.org, the app carries the liveliest minute.

Run: python3 tools/songs.py [words] [tracks]   (needs ffmpeg and numpy; only the named part is fetched again)
"""
import html, json, pathlib, re, subprocess, sys, tempfile, urllib.parse
from concurrent.futures import ThreadPoolExecutor
import numpy as np

SITE = 'https://www.joshwoodward.com'
OUT = pathlib.Path(__file__).resolve().parent.parent / 'Trendy' / 'Music'
# Page on his site -> how it feels, as the app groups them.
SONGS = {
    'CrazyGlue': 'happy', 'Swansong': 'happy', 'GoodbyeToSpring': 'happy', 'Cherubs': 'happy', 'WakeUp': 'happy',
    'LetItIn': 'strong', 'Saboteurs': 'strong', 'TheNest': 'strong',
    'Release': 'calm', 'TheMaze': 'calm', 'DontCloseYourEyes': 'calm',
    'MyFavoriteRegret': 'sad', 'ImLettingGo': 'sad', 'SheDreamsinBlue': 'sad',
}
CLIP = 15
MINUTE = 60
BY4 = 'CC BY 4.0'
BY3 = 'CC BY 3.0'
FREE = 'CC0'
KM = ('KevinMacLeod_2019-04_Discography', 'Kevin MacLeod', BY4)
BFF = ('Directionless_EP-8295', 'Broke For Free', BY3)
AX = ('Audionautix_Tech_Urban_Dance-9869', 'Jason Shaw', BY3)
AC = ('Audionautix_Acoustic-9870', 'Jason Shaw', BY3)
RB = ('LoyaltyFreakMusic-INSTRUMENTALRBBEATSTOSINGORRAPON', 'Loyalty Freak Music', FREE)
LF = ('loyalty-freak-music-lofi-ambient-songs', 'Loyalty Freak Music', FREE)
PA = ('LoyaltyFreakMusicPOSITIVEATTITUDE20170920175908839', 'Loyalty Freak Music', FREE)
RD = ('LoyaltyFreakMusic-ROLLERDISCODANCEDANCE', 'Loyalty Freak Music', FREE)
MB = ('LoyaltyFreakMusicMELODIESWITHABEAT2018030251947223', 'Loyalty Freak Music', FREE)
RO = ('ROBOTDANCE', 'Loyalty Freak Music', FREE)
HE = ('Komiku-HeliceAwesomeDanceAdventure', 'Komiku', FREE)
AD = ('Komiku-ItsTimeForAdventureVol2', 'Komiku', FREE)
TO = ('Enthusiast-12325', 'Tours', BY3)
# Kind -> (album on archive.org, titles).
TRACKS = {
    'funny': [(KM, ['Monkeys Spinning Monkeys', 'Sneaky Snitch', 'Fluffing a Duck', 'Scheming Weasel (faster version)',
                    'Investigations', 'Run Amok', 'Hyperfun', 'Quirky Dog', 'Spazzmatica Polka', 'Local Forecast - Elevator'])],
    'hiphop': [(RB, ['Sunglasses', 'Friend to friend', 'Talk to me', 'I care', 'Dancing Fool', 'Harsh Love', 'Summer Pride',
                     'Hope and Love']), (BFF, ['Night Owl', 'Day Bird', 'Only Instrumental'])],
    'dance': [(KM, ['Cipher', 'Electrodoodle', 'Pamgaea', 'Cut and Run', 'Ouroboros', 'Itty Bitty 8 Bit', 'Laser Groove',
                    'RetroFuture Clean']), (AX, ['Night Rave', 'Sk8board', 'Boom', 'Ecstasy X']), (TO, ['Enthusiast']),
              (RO, ['High Technologic Beat Explosion']), (HE, ['Pop City', 'Disco Challenge'])],
    'groove': [(KM, ['Funkorama', 'Lobby Time', 'George Street Shuffle', 'Cool Vibes', 'Bossa Antigua', 'Acid Trumpet',
                     'Hep Cats']), (RD, ['Roller Fever', "Can't Stop My Feet !", 'Grab A Partner'])],
    'happy': [(KM, ['Carefree', 'Life of Riley', 'Wallpaper', 'Upbeat Forever', 'Beach Party']),
              (PA, ['Hug Convoy', 'Sweet Sun', 'Go to the Picnic']), (AC, ['MOUNTAIN SUN', 'LAZY DAY'])],
    'strong': [(KM, ['Volatile Reaction', 'Movement Proposition', 'Hitman', 'Take a Chance', 'Ice Demon']),
               (AD, ['Battle Theme'])],
    'calm': [(KM, ['Dream Culture', 'Chill Wave', 'Meditation Impromptu 01', 'Airport Lounge']),
             (LF, ['Lack of Color - Aeroplane', 'Lack of Color - Sugar and coffee', 'Lack of Color - Dancing in the street']),
             (MB, ['Beach', 'Softly', 'Sweet You']), (AD, ['Chill Out Theme'])],
    'sad': [(KM, ['Heartbreaking', 'Sad Trio']), (LF, ["I hope you're happy"]), (AD, ['Dreaming of you'])],
    'holiday': [(KM, ['Jingle Bells', 'Deck the Halls', 'Jingle Bells Calm'])],
}
LICENCES = {BY4: '/licenses/by/4.0', BY3: '/licenses/by/3.0', FREE: '/publicdomain/zero/1.0'}


def get(url):
    return subprocess.run(['curl', '-sSfL', '-m', '180', '--retry', '3', '-A', 'song list', url], check=True, capture_output=True).stdout


def words(title, length):
    query = urllib.parse.urlencode({'track_name': title, 'artist_name': 'Josh Woodward'})
    found = [r for r in json.loads(get('https://lrclib.net/api/search?' + query))
             if r.get('syncedLyrics') and abs(r['duration'] - length) <= 2.5
             and r['artistName'].lower() == 'josh woodward']
    if not found:
        return []
    best = min(found, key=lambda r: abs(r['duration'] - length))
    lines = []
    for m in re.finditer(r'^\[(\d+):(\d+(?:\.\d+)?)\](.*)$', best['syncedLyrics'], re.M):
        lines.append({'at': round(int(m[1]) * 60 + float(m[2]), 2), 'text': m[3].strip()})
    return lines


def pack(source, name, start=None):
    """Writes the sound evened out and small, and gives back its loudness every tenth of a second."""
    cut = [] if start is None else ['-ss', str(start), '-t', str(MINUTE)]
    fade = '' if start is None else f',afade=t=out:st={MINUTE - 1}:d=1'
    subprocess.run(['ffmpeg', '-v', 'error', '-y', *cut, '-i', source, '-vn', '-map_metadata', '-1', '-ac', '2', '-ar', '44100',
                    '-af', 'loudnorm=I=-15:TP=-1.5' + fade, '-c:a', 'aac', '-b:a', '80k', '-ar', '44100',
                    '-movflags', '+faststart', OUT / f'{name}.m4a'], check=True)
    return loudness(OUT / f'{name}.m4a')


def loudness(path):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-ac', '1', '-ar', '8000', '-f', 's16le', '-'],
                         check=True, capture_output=True).stdout
    sound = np.frombuffer(raw, np.int16).astype(float) / 32768
    return np.array([np.sqrt(np.mean(sound[i:i + 800] ** 2)) for i in range(0, len(sound) - 799, 800)])


def entry(name, title, artist, mood, link, licence, level, start, lines):
    seconds = np.array([level[i:i + 10].mean() for i in range(0, len(level) - 9, 10)])
    print(name, len(seconds), 's,', len(lines), 'lines, starts at', start, (OUT / f'{name}.m4a').stat().st_size // 1024, 'KB')
    return {'id': name, 'title': title, 'artist': artist, 'mood': mood, 'link': link, 'license': licence,
            'length': round(len(level) / 10, 2), 'start': start,
            'levels': [round(float(v), 2) for v in seconds / seconds.max()], 'lines': lines}


def with_words():
    songs = []
    for slug, mood in SONGS.items():
        page = get(f'{SITE}/song/{slug}').decode('utf8', 'ignore')
        assert 'creativecommons.org/licenses/by/4.0' in page, slug
        title = html.unescape(re.search(r'<title>(.*?) \|', page)[1])
        link = re.search(r'https://www\.joshwoodward\.com/mp3/[^"]+\.mp3', page) or re.search(r'/mp3/[^"]+\.mp3', page)
        name = re.sub(r'[^a-z0-9]', '', slug.lower())
        with tempfile.TemporaryDirectory() as temp:
            mp3 = pathlib.Path(temp) / 'song.mp3'
            mp3.write_bytes(get(urllib.parse.urljoin(SITE, link[0])))
            level = pack(mp3, name)
        lines = words(title, len(level) / 10)
        # The fragment offered first is the loudest one that begins with a line of the words: mostly the chorus.
        starts = [l['at'] for l in lines if l['text'] and l['at'] + CLIP <= len(level) / 10] or [0]
        start = max(starts, key=lambda s: level[int(s * 10):int(s * 10) + CLIP * 10].mean())
        songs.append(entry(name, title, 'Josh Woodward', mood, f'{SITE}/song/{slug}', BY4, level,
                           max(0, round(start - 0.3, 1)), lines))
    return songs


def loudest(level, length):
    """The start of the loudest stretch, moved to where the sound jumps up the most nearby: the beginning of a bar."""
    width = int(length * 10)
    if len(level) <= width:
        return 0.0
    sums = np.convolve(level, np.ones(width), 'valid')
    best = int(sums.argmax())
    low, high = max(1, best - 15), min(len(level) - width, best + 15)
    if high <= low:
        return best / 10
    return max(0, low + int(np.diff(level)[low - 1:high].argmax()) - 1) / 10


def without_words():
    albums = {}

    def one(job):
        mood, (album, artist, licence), title = job
        found = [f for f in albums[album]['files'] if (f.get('title') or '') == title and f['name'].lower().endswith('.mp3')
                 and '_64kb' not in f['name'] and '_vbr' not in f['name']]
        assert found, (album, title)
        file = next((f for f in found if f.get('source') == 'original'), found[0])['name']
        clean = title.removeprefix('Lack of Color - ').replace(' !', '!').replace(' (faster version)', '')
        clean = clean.title() if clean.isupper() else clean
        name = re.sub(r'[^a-z0-9]', '', (artist.split()[0] + clean).lower())[:40]
        with tempfile.TemporaryDirectory() as temp:
            mp3 = pathlib.Path(temp) / 'track.mp3'
            mp3.write_bytes(get(f'https://{albums[album]["d1"]}{albums[album]["dir"]}/{urllib.parse.quote(file)}'))
            whole = loudness(mp3)
            level = pack(mp3, name, loudest(whole, MINUTE) if len(whole) > MINUTE * 10 + 100 else 0)
        # The last second fades away, so the fragment offered first ends before it.
        start = loudest(level[:-10], CLIP)
        link = 'https://incompetech.com' if artist == 'Kevin MacLeod' else f'https://archive.org/details/{album}'
        return entry(name, clean, artist, mood, link, licence, level, start, [])

    jobs = [(mood, album, title) for mood, groups in TRACKS.items() for album, titles in groups for title in titles]
    for album, artist, licence in dict.fromkeys(j[1] for j in jobs):
        albums[album] = json.loads(get(f'https://archive.org/metadata/{album}'))
        assert LICENCES[licence] in albums[album]['metadata']['licenseurl'], album
    with ThreadPoolExecutor(6) as pool:
        return list(pool.map(one, jobs))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    book = OUT / 'songs.json'
    old = json.loads(book.read_text()) if book.exists() else []
    parts = sys.argv[1:] or ['words', 'tracks']
    # Ids are written in posts: a song once offered has to stay.
    first = with_words() if 'words' in parts else [s for s in old if s['lines']]
    rest = without_words() if 'tracks' in parts else [s for s in old if not s['lines']]
    songs = first + rest
    assert len({s['id'] for s in songs}) == len(songs)
    book.write_text(json.dumps(songs, ensure_ascii=False, separators=(',', ':')))
    print(len(songs), 'songs')


main()
