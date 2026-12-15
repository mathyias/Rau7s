# RAU7S

![Logo RAU7S](RAU7S/Assets.xcassets/Wordmark.imageset/Wordmark.png)

Natywna aplikacja fotograficzna na iPhone’a z iOS 17 lub nowszym. Jeden spust migawki tworzy zdjęcie do edycji oraz pięć nieedytowanych klatek RAULS. W głównym widoku przesunięcie **w prawo otwiera następny post**, a w lewo przywraca poprzedni.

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

Źródłem konfiguracji jest [project.yml](project.yml). Pliki Xcode powstają lokalnie. Domyślny Bundle ID to `com.rau7s.app`, wersja marketingowa to `1.0`, a lokalny numer buildu to `1`. Zmień numer lokalnie parametrem `CURRENT_PROJECT_VERSION=42` w wywołaniu `xcodebuild`.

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
xcrun simctl launch "$DEVICE" com.rau7s.app
```

## Zakres MVP

- Posty, relacje, polubienia i komentarze działają lokalnie. Aplikacja zapisuje stan w `Application Support/RAU7S`. Testowanie nie wymaga konta. W tej wersji „publiczne” oznacza widoczność w lokalnym feedzie i profilu. Dane nie synchronizują się między testerami. Publiczna usługa wymaga serwera z uwierzytelnianiem i kontrolą dostępu do każdego pliku kliszy.
- Trzy konta demonstracyjne mają różne stany znajomości. Przełącznik **Nieznajomy / Znajomy** symuluje relację tylko na przykładowym poście. Zmiana faktycznej relacji w tym MVP przywraca domyślny widok. Własne klisze widzi zawsze autor.
- Na iPhonie `AVCaptureVideoDataOutput` dostarcza klatki z jednego strumienia. Aparat wybiera ostatnią dostępną klatkę podglądu w chwili naciśnięcia, dwie wcześniejsze i dwie późniejsze w odstępach około 0,2 s. Klatki mają wspólny pionowy kadr 4∶5. Przy wejściu 1080p typowa rozdzielczość wynosi 1080 × 1350. Przerwa w strumieniu unieważnia niekompletne ujęcie.
- Klisza zawiera **pięć nieedytowanych JPEG**, w tym oryginał zdjęcia głównego. To klatki wideo po standardowym przetworzeniu przez aparat, bez filtrów aplikacji. Nie są plikami matrycowymi RAW/DNG. Edycja Core Image dotyczy osobnego `public.jpg`. Zdjęcia zostają zapisane razem po wybraniu **Opublikuj**. Powtórzenie ujęcia usuwa robocze klatki z pamięci.
- Funkcja udostępniania przekazuje systemowi wyłącznie zdjęcie główne. Aplikacja nie wymaga uprawnień do mikrofonu ani biblioteki Zdjęć.
- Wygenerowane sekwencje demonstracyjne znajdują się w [Samples](RAU7S/Samples). Symulator używa serii z samochodem i oznacza tryb na podglądzie. Odmowa dostępu na urządzeniu wyświetla komunikat z możliwością ponowienia.
- Oryginalny znak i ikona 1024 × 1024 są dołączone do [katalogu zasobów](RAU7S/Assets.xcassets). Tylko opcjonalne odtworzenie ich z obrysów przez `python3 tools/draw_brand.py` wymaga Pillow.

## Sprawdzenie przed dystrybucją

1. Na pierwszym zdjęciu wybierz **Nieznajomy**. Sprawdź brak przycisku kliszy. Wybierz **Znajomy**, otwórz **RAULS** i wybierz kolejno pięć klatek.
2. Przesuń zdjęcie w prawo, a następnie w lewo. Sprawdź granice feedu i strzałki. Dotknij zdjęcia i rozsuń palce. Otwórz profil autora i wróć przez miniaturę.
3. Zaakceptuj zaproszenie Leo. Polub zdjęcie i dodaj komentarz. Po ponownym uruchomieniu sprawdź stan znajomości i post.
4. W aparacie sprawdź numer buildu, zrób zdjęcie, wybierz Noir i zmień kontrast. Po publikacji sprawdź feed, profil, oryginał na kliszy i systemowe udostępnianie.
5. Na prawdziwym iPhonie sprawdź oba obiektywy na ruchomym obiekcie, odmowę uprawnień i powrót z tła. Symulator pozwala przetestować edycję i zapis, ale nie odwzorowuje czasów przechwytywania.

[Tests](Tests) zawiera testy kolejności i przerwań przechwytywania oraz trwałości, widoczności i rozdzielenia plików. Uruchamia je `./tools/test.sh`. [Workflow iOS Simulator](.github/workflows/build.yml) uruchamia testy i kompilację na macOS przy pull requestach, pushach na gałęzie inne niż main i ręcznie.

## TestFlight

[Instrukcja konfiguracji](docs/TestFlight.md) opisuje rejestrację identyfikatora, rekordu aplikacji i trzech sekretów GitHub. Push do `main` uruchamia [testflight.yml](.github/workflows/testflight.yml). Runner pobiera numer buildu z App Store Connect, tworzy certyfikat i profil, buduje podpisaną IPA, wysyła ją i czeka na zakończenie przetwarzania. Nie dodawaj plików kluczy ani profili do repozytorium.
