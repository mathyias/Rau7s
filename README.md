# RAU7S

![Logo RAU7S](RAU7S/Assets.xcassets/Wordmark.imageset/Wordmark.png)

Aplikacja fotograficzna na iPhone’a i iPada z iOS lub iPadOS 17+. Pionowy feed prezentuje publikacje z opisami, reakcjami i komentarzami. Po jednym naciśnięciu migawki autor może edytować zdjęcie główne. Znajomi, którym udostępnił RAULS, zobaczą także cztery nieedytowane kadry z chwili przed i po zdjęciu.

## Budowanie w Terminalu na macOS

Potrzebujesz pełnej instalacji Xcode z SDK iOS i narzędziem `xcodebuild`. Użyj aktualnego stabilnego Xcode 26 lub nowszego dla TestFlight. Sam pakiet Command Line Tools nie zawiera SDK. Jeżeli masz kilka instalacji, wskaż odpowiednią przez `DEVELOPER_DIR`. Na świeżej maszynie po zaakceptowaniu licencji Apple wykonaj jednorazową konfigurację `sudo xcodebuild -runFirstLaunch`.

W katalogu z `project.yml` uruchom

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
brew install xcodegen
./tools/test.sh
./tools/build.sh
```

[Skrypt kompilacji](tools/build.sh) generuje `RAU7S.xcodeproj`, sprawdza współdzielony schemat, wykonuje czystą kompilację bez podpisu i sprawdza zasoby w pliku aplikacji. Projekt nie używa Swift Package Managera, CocoaPods ani zewnętrznych bibliotek. Polecenia samej kompilacji to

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

- **Główna** pokazuje wszystkie wpisy w kolejności publikacji. Filtr w nagłówku ogranicza widok do zdjęć znajomych. Stuknij zdjęcie, żeby otworzyć post, lub ikonę dymku, żeby przejść do dyskusji. W szczegółach stuknij zdjęcie jeszcze raz, aby je powiększyć. Przycisk udostępniania przekazuje wyłącznie zdjęcie główne.
- **Znajomi** pozwalają wysyłać, wycofywać, akceptować i odrzucać zaproszenia. Menu pod nazwą znajomego reguluje, czy widzi Twoje RAULS. Możesz również zakończyć znajomość. Zablokowany wcześniej dostęp do klatek pozostaje zablokowany po ponownym dodaniu tej samej osoby.
- **Zapisane** przechowuje zakładki bieżącego profilu. Zapisanie posta nie przyznaje dostępu do klatek.
- **Profil** umożliwia zmianę nazwy, identyfikatora, biogramu i awatara. Stuknij miniaturę, a następnie menu ••• własnego posta. Możesz zmienić opis i obraz, ograniczyć widoczność kliszy do siebie lub usunąć publikację. Ponowne nakładanie filtrów korzysta z oryginalnego kadru środkowego. Zmiana samego tekstu zachowuje dotychczasowe zdjęcie.

Wąski ekran korzysta z jednej kolumny. Przy szerokości co najmniej 680 punktów feed ma dwie kolumny, a w szczegółach dyskusja znajduje się obok zdjęcia. Układ reaguje na bieżący rozmiar okna, obrót i wielkość tekstu. Przy rozmiarach dostępności wraca do jednej kolumny. Aparat i edytor również zmieniają układ. Aplikacja nie zakłada konkretnej nazwy modelu urządzenia ani fizycznej pozycji zawiasu.

## Profile i prywatność

Profile i ich dane działają lokalnie w jednej instalacji aplikacji. Stuknij napis RAU7S lub **Profil → Przełącz profil**, aby odpowiedzieć na zaproszenie z innego profilu. Na początku aktywny jest profil @ja, Iga jest znajomą, Leo oczekuje na akceptację, a Maks nie jest znajomym. Po aktualizacji z pierwszej wersji aplikacja odczytuje dotychczasowe dane z `Application Support/RAU7S`.

Każda osoba z dostępem do odblokowanej aplikacji może przełączyć profil. W tej wersji „publiczne” oznacza widoczność dla pozostałych lokalnych profili. Nie ma synchronizacji między telefonami ani zdalnego uwierzytelniania. Dostęp między urządzeniami wymagałby serwera kontrolującego sesje oraz prawo odczytu każdego pliku.

## Aparat i zasoby

`AVCaptureVideoDataOutput` dostarcza klatki z jednego strumienia. Aparat wybiera ostatni dostępny kadr w chwili naciśnięcia, dwie wcześniejsze i dwie późniejsze klatki w odstępach około 0,2 s. Klatki mają wspólny kadr 4∶5. Przy pionowym wejściu 1080p typowa rozdzielczość wynosi 1080 × 1350. Przerwa w strumieniu unieważnia niekompletne ujęcie.

Na dysku pozostaje pięć nieedytowanych plików JPEG po systemowym przetwarzaniu obrazu z aparatu. To klatki wideo, bez danych RAW/DNG z matrycy. Wyłącznie cztery klatki **−2, −1, +1, +2** są dostępne w kliszy. Oryginał środkowy jest źródłem do edycji przez autora. Zapis następuje po wybraniu **Opublikuj**. Powtórzenie ujęcia usuwa robocze klatki z pamięci.

Symulator korzysta z sekwencji samochodu w [Samples](RAU7S/Samples). Aplikacja nie wymaga uprawnień do mikrofonu ani biblioteki zdjęć. W [katalogu zasobów](RAU7S/Assets.xcassets) znajdują się znak i ikona 1024 × 1024. Opcjonalne odtworzenie ich z obrysów przez `python3 tools/draw_brand.py` wymaga Pillow.

## Sprawdzenie wydania

1. Na profilu @ja sprawdź brak klatek u Leo. Przyjmij jego zaproszenie i otwórz każdą z czterech klatek. Usuń go ze znajomych i sprawdź, czy klisza zniknęła.
2. Zaproś Maksa, przełącz profil na jego konto i zaakceptuj. Wróć do @ja, wyłącz Maksowi dostęp do własnych RAULS i sprawdź asymetrię po przełączeniu profilu.
3. Zrób zdjęcie, ustaw Noir i zmień kontrast. Sprawdź niezmienione klatki. Edytuj post, wybierz nowy awatar z siatki zdjęć, dodaj komentarz i zakładkę. Uruchom ponownie aplikację i sprawdź zapis.
4. Sprawdź pion, poziom, wąskie i szerokie okno, tryb jasny i ciemny oraz duży tekst. Na urządzeniu sprawdź oba obiektywy na ruchomym obiekcie, odmowę uprawnień i powrót z tła.

[Tests](Tests) zawiera testy kolejności i przerwań przechwytywania oraz trwałości, widoczności i rozdzielenia plików. Uruchamia je `./tools/test.sh`. [Workflow iOS Simulator](.github/workflows/build.yml) uruchamia testy i kompilację na macOS przy pull requestach, pushach na gałęzie inne niż main i ręcznie.

## TestFlight

[Instrukcja konfiguracji](docs/TestFlight.md) opisuje rejestrację identyfikatora, rekordu aplikacji i trzech sekretów GitHub. Push do `main` uruchamia [testflight.yml](.github/workflows/testflight.yml). Runner pobiera numer buildu z App Store Connect, tworzy certyfikat i profil, buduje podpisaną IPA, wysyła ją i czeka na zakończenie przetwarzania. Nie dodawaj plików kluczy ani profili do repozytorium.
