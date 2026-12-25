# Trendy

<img src="web/icon.png" width="96" alt="Logo Trendy">

Aplikacja społecznościowa na iPhone’a i iPada, projektowana najpierw pod **iPhone Duo**. Wrzucasz zdjęcie albo film, a każdy może odpowiedzieć swoim. Wtedy z posta sam robi się trend i zaczyna się walka o pierwsze miejsce.

**[whostrendy.com](https://whostrendy.com)** · **[Konfiguracja Firebase](FIREBASE_SETUP.md)** · **[Wydania TestFlight](docs/TestFlight.md)**

Repozytorium, projekt Xcode i schemat nadal nazywają się `RAU7S`, a Bundle ID to `pl.rauls`. To nazwy techniczne z początku projektu; użytkownik widzi tylko „Trendy”.

## Jak działa

- **Feed.** W dół następny post, w trendzie w bok następny rywal. Zakładki „Dla Ciebie” i „Znajomi”. Stuknięcie zdjęcia lub filmu włącza i wyłącza dźwięk posta.
- **Trend.** Powstaje, gdy ktoś stuknie „Trenduj” i odpowie swoim postem. O miejscu decydują serca i liczba osób, które skomentowały. Własne się nie liczą, a jedna osoba liczy się raz. Nie ma limitu czasu, a podpis „Start trendu” zostaje przy pierwszym poście.
- **Komentarze** płyną pod postem od najpopularniejszych. Na rozłożonym ekranie cała rozmowa stoi obok.
- **Aparat i studio.** Zdjęcie 4∶5 albo film do 15 sekund, z aparatu lub galerii (nagrywany do piosenki do 30 sekund). Filtry, tekst, naklejki, rysunek i muzyka.
- **Dźwięki.** Muzyka z internetu, utwory z aplikacji i dźwięki dodane przez ludzi. Trendując post z muzyką, można wziąć tę samą nutę albo ją pominąć.
- **Odkrywaj.** Trendy „Na topie”, wyszukiwanie osób i znaczników.
- **Znajomi, wiadomości, powiadomienia, profil** z zapisanymi postami oraz blokowanie i zgłaszanie.
- **Języki:** polski, angielski, niemiecki, francuski, hiszpański i włoski. Język jest taki jak w systemie, a dla pozostałych angielski. Wygląd jasny, ciemny albo systemowy.

## Własne dźwięki i ich limity

| Zasada | Gdzie jest pilnowana |
|---|---|
| 1–15 sekund, nazwa do 40 znaków, 5 dźwięków na dobę | [firestore.rules](firestore.rules) |
| Do 1 MB, tylko `audio/mp4`, plik dopiero po dokumencie, bez podmiany | [storage.rules](storage.rules) |
| Licznik użyć bez postów autora dźwięku | [functions/sounds.js](functions/sounds.js) |
| Ukrycie po zgłoszeniach 3 różnych osób, do decyzji moderatora | [functions/sounds.js](functions/sounds.js), panel `/admin` |

## Budowa

| Katalog | Zawartość |
|---|---|
| [RAU7S/Views](RAU7S/Views) | Ekrany w SwiftUI. Przyciski stron stoją po prawej, w kolumnie menu ([Rail.swift](RAU7S/Views/Rail.swift)). |
| [RAU7S/Camera](RAU7S/Camera) | Aparat, wybór z galerii, studio, muzyka i nagrywanie dźwięków. |
| [RAU7S/Model](RAU7S/Model) | Stan aplikacji, trendy, znaczniki, odtwarzanie muzyki. |
| [RAU7S/Cloud](RAU7S/Cloud) | Firebase Auth, Firestore i Storage. |
| [LiveActivity](LiveActivity) | Postęp publikacji w Dynamic Island i na ekranie blokady. |
| [functions](functions) | Cloud Functions: powiadomienia, miejsca w trendach, liczniki, usuwanie konta, API panelu. |
| [web](web) | Strona whostrendy.com i panel `/admin`. |
| [Tests](Tests) | Testy logiki w Swift i testy reguł Firebase w emulatorze. |

Projekt Xcode powstaje z [project.yml](project.yml) przez XcodeGen. Minimalny system to iOS 17, SDK to iOS 27.

## Muzyka i licencje

- Utwory w [RAU7S/Music](RAU7S/Music) mają licencje CC BY albo CC0. Pobiera je i sprawdza `python3 tools/songs.py`.
- Muzyka z internetu to 30-sekundowe fragmenty z iTunes, a teksty z czasami pochodzą z LRCLIB. Post zapisuje numer utworu, tytuł, wykonawcę, adres fragmentu i wersy wybranych 15 sekund. Moment, od którego zaczyna się fragment, jest w kolekcji `songs`. Posty z utworami z Audius nadal grają. Administrator może wyłączyć muzykę Apple dla wszystkich w panelu `/admin` → Muzyka (dokument `config/music`).
- Autorzy i licencje są w aplikacji: Ustawienia → O aplikacji → Autorzy i licencje.
- Uwaga: warunki iTunes nie pozwalają używać fragmentów jako podkładu do zdjęć i filmów, a teksty piosenek wymagają zgody właścicieli praw.

## Budowanie na Macu

Potrzebny jest pełny Xcode 27.x. Umieść `GoogleService-Info.plist` w katalogu `RAU7S` (Git go ignoruje). Bez niego aplikacja się zbuduje, ale pokaże tylko komunikat o braku konfiguracji.

```bash
brew install xcodegen
./tools/test.sh    # testy logiki
./tools/build.sh   # projekt i kompilacja na symulator, bez podpisu
```

Testy reguł nie potrzebują Maca ani kluczy, tylko Node.js 22 i Javy 21:

```bash
bash Tests/Firebase/run.sh
python3 Tests/Firebase/check_docs.py
```

Po zmianie reguł skopiuj je też do [FIREBASE_SETUP.md](FIREBASE_SETUP.md); pilnuje tego drugie polecenie.

## GitHub Actions

| Workflow | Kiedy | Co robi |
|---|---|---|
| iOS Simulator | push na gałąź roboczą | testy, kompilacja, zrzuty ekranów |
| TestFlight | push do `main` | podpisany build i wysyłka do Apple |
| Firebase rules / functions / hosting | zmiana w ich plikach na `main` | testy i wdrożenie |
| iOS UI tests | ręcznie | testy na koncie testowym |

Zrzuty zamawia wpis `[pictures: feed profile]` w opisie commita. Powstają na symulatorze iPhone’a Duo, złożonym i rozłożonym ([tools/screens.sh](tools/screens.sh)), i trafiają do logu zaszyfrowane, bo repozytorium jest publiczne.

Nie dodawaj do repozytorium kluczy, profili, `GoogleService-Info.plist` ani zrzutów z danymi ludzi. Sekrety są tylko w GitHub Secrets.
