# RAULS

![Logo RAU7S](RAU7S/Assets.xcassets/Wordmark.imageset/Wordmark.png)

Aplikacja społecznościowa na iPhone’a i iPada. Feed przewija się **poziomo**. Przesunięcie palcem w prawo pokazuje następny post, w lewo poprzedni. Jedno naciśnięcie migawki rejestruje zdjęcie główne i nagranie RAULS: ok. 1,5 s przed nim i 1,5 s po nim, bez dźwięku.

**[Połączenie z Firebase krok po kroku](FIREBASE_SETUP.md)** · **[Konfiguracja TestFlight](docs/TestFlight.md)**

Wydania TestFlight wymagają sekretu GitHub Actions `GOOGLE_SERVICE_INFO_PLIST` z pełną treścią XML. Aplikacja używa Firebase Auth, Cloud Firestore i Cloud Storage. GitHub Actions używa obrazu `xcode-27`, najnowszego dostępnego stabilnego Xcode 27.x i zgodnego iOS SDK 27.x. Zachowano minimalną wersję systemu 17 dla dotychczasowych testerów.

## Budowanie w Terminalu na macOS

Potrzebujesz pełnej instalacji Xcode z SDK iOS i narzędziem `xcodebuild`. Użyj aktualnego stabilnego Xcode 27.x dla zgodności z TestFlight. Sam pakiet Command Line Tools nie zawiera SDK. Jeżeli masz kilka instalacji, wskaż odpowiednią przez `DEVELOPER_DIR`. Na świeżej maszynie po zaakceptowaniu licencji Apple wykonaj jednorazową konfigurację `sudo xcodebuild -runFirstLaunch`.

W katalogu z `project.yml` uruchom

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
brew install xcodegen
./tools/test.sh
./tools/build.sh
```

[Skrypt kompilacji](tools/build.sh) generuje `RAU7S.xcodeproj`, sprawdza współdzielony schemat, wykonuje czystą kompilację bez podpisu i sprawdza zasoby w pliku aplikacji. XcodeGen deklaruje Firebase Apple SDK 13.3.0 przez Swift Package Manager. Pierwsze budowanie wymaga internetu. Przed generowaniem projektu umieść plik klienta w `RAU7S/GoogleService-Info.plist`. Bez niego aplikacja się zbuduje, ale pokaże tylko komunikat o braku konfiguracji. Polecenia samej kompilacji to

```bash
xcodegen generate
xcodebuild -project RAU7S.xcodeproj -scheme RAU7S -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$PWD/build" \
  CODE_SIGNING_ALLOWED=NO clean build
```

Źródłem konfiguracji jest [project.yml](project.yml). Pliki Xcode powstają lokalnie. Domyślny Bundle ID to `pl.rauls`, wersja marketingowa to `1.0`, a lokalny numer buildu to `1`. Zmień numer lokalnie parametrem `CURRENT_PROJECT_VERSION=42` w wywołaniu `xcodebuild`.

### Uruchomienie na symulatorze

Na maszynie z zainstalowanym środowiskiem wykonawczym iOS poniższe polecenia wybierają pierwszego dostępnego iPhone’a. W razie braku środowiska pobierz je przez `xcodebuild -downloadPlatform iOS`.

```bash
DEVICE="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for osname, rows in devices.items()
           if ".iOS-" in osname and int(osname.split(".iOS-")[1].split("-")[0]) >= 17
           for d in rows if d["name"].startswith("iPhone")))')"
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" build/Build/Products/Debug-iphonesimulator/RAU7S.app
xcrun simctl launch "$DEVICE" pl.rauls
```

## Obsługa

Przy zimnym starcie logo pozostaje na ekranie przez minimum 1,35 s. Jeśli trwa przywracanie sesji lub pobieranie pierwszych postów, animacja czeka do 2 s dłużej. Przy pustej bazie można przejrzeć przykładową sekwencję klatek przed otwarciem aparatu. Przykład nie jest postem i nie trafia do Firestore.

- **Główna** pokazuje wszystkie wpisy w kolejności publikacji. Filtr w nagłówku ogranicza widok do zdjęć znajomych. Stuknij zdjęcie, żeby otworzyć post, lub ikonę dymku, żeby przejść do dyskusji. W szczegółach stuknij zdjęcie jeszcze raz, aby je powiększyć. Przycisk udostępniania przekazuje wyłącznie zdjęcie główne.
- **Utwórz (+)** otwiera aparat z każdej zakładki.
- **Znajomi** pozwalają wysyłać, wycofywać, akceptować i odrzucać zaproszenia. Menu pod nazwą znajomego reguluje, czy widzi Twoje RAULS. Możesz również zakończyć znajomość. Po ponownym zaakceptowaniu zaproszenia w Firebase powstaje nowa relacja z domyślną zgodą.
- **Zapisane** przechowuje zakładki bieżącego profilu. Zapisanie posta nie przyznaje dostępu do klatek.
- **Profil** umożliwia zmianę nazwy, identyfikatora, biogramu i awatara. Stuknij miniaturę, a następnie menu ••• własnego posta. Możesz zmienić opis i obraz, ograniczyć widoczność kliszy do siebie lub usunąć publikację. Ponowne nakładanie filtrów korzysta z oryginalnego kadru środkowego. Zmiana samego tekstu zachowuje dotychczasowe zdjęcie.

W oknach o szerokości co najmniej 350 i wysokości co najmniej 370 punktów nawigacja zajmuje własną kolumnę po prawej. W mniejszych oknach przechodzi pod zawartość. Nad zdjęciem w wysokim oknie znajduje się przewijany rząd autorów. Dotknięcie awatara przenosi do ostatniego posta tej osoby, a plus otwiera aparat.

Jeden post zajmuje jedną stronę. Na wąskim ekranie autor i podpis znajdują się na gradiencie zdjęcia, a reakcje i klisza pod nim. Szeroki układ pokazuje obok zdjęcia także trzy ostatnie komentarze oraz wszystkie dostępne klatki z publicznym środkiem 0. W oknach o małej wysokości można przewijać długi opis i kliszę w obrębie jednego posta. Obszar nawigacji systemowej ma zarezerwowaną przestrzeń. Układ dopasowuje się do dostępnego miejsca w trybie złożonym i rozłożonym, orientacji, wielkości tekstu oraz bezpiecznych stref. Nie wymaga rozpoznawania nazwy urządzenia ani zakładania konkretnej pozycji zawiasu.

## Profile i prywatność

Przy konfiguracji Firebase zarejestruj konto e-mailem i hasłem. Wyszukaj znajomego w katalogu profili. Wylogowanie jest dostępne w zakładce Profil. Zasady dostępu i instrukcję testu z dwoma użytkownikami zawiera [FIREBASE_SETUP.md](FIREBASE_SETUP.md).

Aplikacja nie ma trybu offline ani kont przykładowych. Bez pliku klienta Firebase pokazuje komunikat o braku konfiguracji konta. Testy UI logują się na prawdziwe konto testowe (sekrety `UITEST_EMAIL` i `UITEST_PASSWORD`, patrz [FIREBASE_SETUP.md](FIREBASE_SETUP.md#konto-testowe-dla-ci)). Bez sekretów są pomijane.

## Aparat i zasoby

`AVCaptureVideoDataOutput` dostarcza klatki z jednego strumienia, ok. 30 na sekundę. Aparat trzyma w pamięci ostatnie 1,5 s jako małe kopie 720 × 900. Naciśnięcie migawki zapisuje najbliższy kadr jako zdjęcie (przy pionowym wejściu 1080p typowo 1080 × 1350) i nagrywa jeszcze 1,5 s. Zdjęcie i nagranie mają ten sam kadr 4∶5. Przerwa w strumieniu unieważnia niekompletne ujęcie.

Nagranie to plik MP4 (H.264, bez dźwięku, ok. 1 MB). Filtry dotyczą tylko zdjęcia, nagranie pozostaje surowe. Zapis następuje po wybraniu **Opublikuj**. Powtórzenie ujęcia usuwa je z pamięci. Posty sprzed tej zmiany mają zamiast nagrania pięć plików JPEG i nadal się odtwarzają.

Studio po zrobieniu zdjęcia ([PhotoEditor](RAU7S/Camera/PhotoEditor.swift)) ma filtry, suwaki, tekst, naklejki, rysowanie i muzykę. Zdjęcie wychodzi z nimi na stałe, nagranie RAULS zostaje surowe. Utwory są w [Music](RAU7S/Music), śpiewane razem z tekstem i czasami linijek; pobiera je `python3 tools/songs.py`, który sprawdza licencję każdego (tylko CC BY i CC0). Autorzy i licencje są na karcie posta i w O aplikacji. Duży katalog pochodzi z [Audius](https://docs.audius.co) (Open Music License): aplikacja szuka w nim i strumieniuje utwór, a post zapisuje tylko identyfikator, tytuł, wykonawcę, link i długość. Remiksy, covery, utwory płatne, oznaczone jako wulgarne i z zakazem użycia komercyjnego są pomijane ([Song.swift](RAU7S/Model/Song.swift)). Darmowy plan ma limit 10 zapytań na sekundę i 500 tys. miesięcznie. Post zapisuje tylko identyfikator piosenki, początek 15-sekundowego fragmentu i to, czy pokazać tekst. Utworów z Apple Music umowa dewelopera nie pozwala łączyć ze zdjęciami (punkt 3.3.6 D).

Film ma do 15 s. Aparat zapisuje go na bieżąco do pliku ([Film.swift](RAU7S/Camera/Film.swift)), a 1,5 s sprzed startu i po końcu trafia osobno do nagrania RAULS, surowego i bez dźwięku. Filtry, rysunki i naklejki są nakładane na film dopiero przy wysyłaniu. Wyciszenie albo piosenka usuwa nagrany dźwięk z pliku. W feedzie film rusza bez dźwięku, gdy przewijanie się zatrzyma.

Symulator używa przykładowych klatek z [Samples](RAU7S/Samples) zamiast aparatu. O mikrofon aplikacja pyta dopiero po wybraniu trybu Film; bez zgody film jest niemy. Biblioteki zdjęć nie potrzebuje. W [katalogu zasobów](RAU7S/Assets.xcassets) znajdują się znak i ikona 1024 × 1024. Opcjonalne odtworzenie ich z obrysów przez `python3 tools/draw_brand.py` wymaga Pillow.

## Sprawdzenie wydania

Wykonaj [scenariusz dwóch kont](FIREBASE_SETUP.md#7-sprawdzenie). Poniższe kroki dotyczą jednego konta.

1. Na profilu @ja sprawdź brak klatek u Leo. Przyjmij jego zaproszenie i otwórz każdą z czterech klatek. Usuń go ze znajomych i sprawdź, czy klisza zniknęła.
2. Zaproś Maksa, przełącz profil na jego konto i zaakceptuj. Wróć do @ja, usuń Maksa ze znajomych i sprawdź, że obaj tracą dostęp do klatek.
3. Zrób zdjęcie, ustaw Noir i zmień kontrast. Sprawdź niezmienione klatki. Edytuj post, wybierz nowy awatar z siatki zdjęć, dodaj komentarz i zakładkę. Uruchom ponownie aplikację i sprawdź zapis.
4. Sprawdź pion, poziom, wąskie i szerokie okno, ciemny motyw oraz duży tekst. Na urządzeniu sprawdź oba obiektywy na ruchomym obiekcie, odmowę uprawnień i powrót z tła.

[Tests](Tests) zawiera testy kolejności i przerwań przechwytywania oraz trwałości, widoczności i rozdzielenia plików. Uruchamia je `./tools/test.sh`. [Workflow iOS Simulator](.github/workflows/build.yml) uruchamia testy i kompilację na macOS przy pull requestach, pushach na gałęzie robocze i ręcznie. Testy UI mają osobny workflow [iOS UI tests](.github/workflows/ui-tests.yml), uruchamiany tylko ręcznie. W czystej kopii bez pliku Firebase uruchom `./tools/ui-test.sh`, aby sprawdzić w symulatorze iOS 27 poziome przewijanie, boczny pasek, dostęp do klatek oraz układ dwukolumnowy. Test używa dwóch symulatorów. Wybiera iPhone Duo, jeśli jest dostępny, oraz iPada do sprawdzenia szerokiego okna. Test nie steruje zawiasem Duo. Osobna specyfikacja `project-ui.yml` dodaje tylko cel testowy.

Każdy nowy post ma nagranie RAULS. Nie można go wyłączyć ani usunąć osobno od posta. Starsze posty mają klatki RAULS: w pełnoekranowym podglądzie znajomego klatka 0 to zdjęcie po edycji. Niezmieniony oryginał środka sekwencji jest dostępny wyłącznie dla autora.

## TestFlight

[Instrukcja konfiguracji](docs/TestFlight.md) opisuje rejestrację identyfikatora, rekordu aplikacji i trzech sekretów GitHub. Push do `main` uruchamia [testflight.yml](.github/workflows/testflight.yml). Runner pobiera numer buildu z App Store Connect, tworzy certyfikat i profil, buduje podpisaną IPA, wysyła ją i czeka na zakończenie przetwarzania. Nie dodawaj plików kluczy ani profili do repozytorium.
