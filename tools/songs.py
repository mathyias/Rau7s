#!/usr/bin/env python3
"""Fetches the songs a photo can carry and writes them to RAU7S/Music.

All of them are by Josh Woodward, who gives his songs (words and recording) to everyone under Creative Commons
Attribution 4.0: https://www.joshwoodward.com/faq. The licence asks for his name, the licence and a note of changes;
the app shows them with every song. The times of the words come from lrclib.net.

Run: python3 tools/songs.py   (needs ffmpeg and numpy)
"""
import html, json, pathlib, re, subprocess, tempfile, urllib.parse
import numpy as np

SITE = 'https://www.joshwoodward.com'
OUT = pathlib.Path(__file__).resolve().parent.parent / 'RAU7S' / 'Music'
# Page on his site -> how it feels, as the app groups them.
SONGS = {
    'CrazyGlue': 'happy', 'Swansong': 'happy', 'GoodbyeToSpring': 'happy', 'Cherubs': 'happy', 'WakeUp': 'happy',
    'LetItIn': 'strong', 'Saboteurs': 'strong', 'TheNest': 'strong',
    'Release': 'calm', 'TheMaze': 'calm', 'DontCloseYourEyes': 'calm',
    'MyFavoriteRegret': 'sad', 'ImLettingGo': 'sad', 'SheDreamsinBlue': 'sad',
}
CLIP = 15


def get(url):
    return subprocess.run(['curl', '-sSfL', '-m', '90', '-A', 'RAULS song list', url], check=True, capture_output=True).stdout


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


def main():
    OUT.mkdir(parents=True, exist_ok=True)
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
            subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', mp3, '-vn', '-map_metadata', '-1', '-ac', '2', '-ar', '44100',
                            '-af', 'loudnorm=I=-15:TP=-1.5', '-c:a', 'aac', '-b:a', '80k', '-ar', '44100',
                            '-movflags', '+faststart', OUT / f'{name}.m4a'], check=True)
            raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', OUT / f'{name}.m4a', '-ac', '1', '-ar', '8000', '-f', 's16le', '-'],
                                 check=True, capture_output=True).stdout
        sound = np.frombuffer(raw, np.int16).astype(float) / 32768
        length = len(sound) / 8000
        level = np.array([np.sqrt(np.mean(sound[i * 8000:(i + 1) * 8000] ** 2)) for i in range(int(length))])
        lines = words(title, length)
        # The fragment offered first is the loudest one that begins with a line of the words: mostly the chorus.
        starts = [l['at'] for l in lines if l['text'] and l['at'] + CLIP <= length] or [0]
        start = max(starts, key=lambda s: level[int(s):int(s) + CLIP].mean())
        songs.append({'id': name, 'title': title, 'artist': 'Josh Woodward', 'mood': mood, 'link': f'{SITE}/song/{slug}',
                      'length': round(length, 2), 'start': max(0, round(start - 0.3, 1)),
                      'levels': [round(float(v), 2) for v in level / level.max()], 'lines': lines})
        print(name, round(length), 's,', len(lines), 'lines, starts at', songs[-1]['start'],
              (OUT / f'{name}.m4a').stat().st_size // 1024, 'KB')
    (OUT / 'songs.json').write_text(json.dumps(songs, ensure_ascii=False, separators=(',', ':')))


main()
