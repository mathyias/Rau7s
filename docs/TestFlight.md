# RAU7S w TestFlight

Każdy push do `main` uruchamia [workflow TestFlight](../.github/workflows/testflight.yml) na `xcode-27`. Możesz również uruchomić publikację ręcznie w **Actions → TestFlight → Run workflow**, wybierając gałąź `main`. GitHub kolejkuje publikacje. Po udanym przebiegu build znajdziesz w **App Store Connect → RAU7S → TestFlight**. Grupy testerów i ewentualną recenzję zewnętrzną konfigurujesz w App Store Connect.

## Pierwsza konfiguracja

1. Użyj zespołu Apple Developer Program, do którego należy identyfikator `pl.rauls`. Skrypt odczytuje go z ustawień projektu. Konfiguracja klienta Firebase musi odpowiadać temu samemu identyfikatorowi.
2. Sprawdź, czy w App Store Connect masz dostęp do rekordu aplikacji iOS z tym samym identyfikatorem. Upewnij się, że zespół zaakceptował wymagane umowy i ma jeden aktywny certyfikat **Apple Distribution** z kluczem prywatnym (patrz sekcja „Stały certyfikat Distribution”).
3. W **Users and Access → Integrations → App Store Connect API → Team Keys** utwórz klucz zespołu z rolą **Admin**. Skrypt potrzebuje dostępu do certyfikatów i profili oraz prawa wysyłania buildów. Zachowaj pobrany plik `.p8` poza katalogiem repozytorium.
4. W repozytorium GitHub otwórz **Settings → Secrets and variables → Actions** i dodaj sekrety Apple, sekrety certyfikatu oraz wymagany sekret konfiguracji klienta Firebase. Chroń gałąź `main` przed niezaufanymi zmianami kodu i workflow.

| Sekret | Wartość |
| --- | --- |
| `ASC_KEY_ID` | Key ID klucza zespołu |
| `ASC_ISSUER_ID` | Issuer ID z App Store Connect |
| `ASC_KEY_P8` | Pełna, wielowierszowa zawartość pliku `.p8` wraz z liniami BEGIN i END, bez dodatkowego kodowania |
| `DISTRIBUTION_CERT_P12` | Stały certyfikat Apple Distribution z kluczem prywatnym jako plik `.p12` zakodowany w Base64 (`base64 -i dist.p12 \| pbcopy`) |
| `DISTRIBUTION_CERT_PASSWORD` | Hasło ustawione przy eksporcie pliku `.p12` |
| `DISTRIBUTION_PROFILE` | Opcjonalnie: stały profil App Store (`.mobileprovision`) w Base64. Bez niego skrypt tworzy tymczasowy profil dla stałego certyfikatu i usuwa go po przebiegu |
| `GOOGLE_SERVICE_INFO_PLIST` | Pełny, wielowierszowy tekst XML z `GoogleService-Info.plist` dla `pl.rauls`, bez kodowania Base64. Brak sekretu zatrzymuje publikację. |

Szczegóły konfiguracji Google znajdują się w [instrukcji Firebase](../FIREBASE_SETUP.md). Po dodaniu lub wymianie sekretu uruchom nowy build. Skrypt sprawdza poprawność pliku przed generowaniem projektu oraz jego obecność i zgodność w gotowej IPA. Nie wstawiaj klucza prywatnego konta usługi do aplikacji. Każdy użytkownik może odczytać publiczną konfigurację z paczki, dlatego dostęp do danych muszą kontrolować reguły Firebase.

## Stały certyfikat Distribution

Zespół Apple ma limit certyfikatów Distribution, więc workflow używa jednego stałego certyfikatu zamiast tworzyć nowy przy każdym buildzie.

1. Na Macu otwórz **Dostęp do pęku kluczy** i znajdź certyfikat **Apple Distribution** z rozwijanym kluczem prywatnym. Jeśli go nie masz: w **Certificates, Identifiers & Profiles → Certificates** utwórz certyfikat **Apple Distribution** z CSR wygenerowanym w Dostępie do pęku kluczy (Asystent certyfikatów → Zażądaj certyfikatu od urzędu certyfikacji), pobierz go i dwukrotnie kliknij.
2. Zaznacz certyfikat razem z kluczem, wybierz **Eksportuj** w formacie `.p12` i ustaw hasło.
3. Zakoduj plik: `base64 -i dist.p12 | pbcopy` i wklej wynik jako sekret `DISTRIBUTION_CERT_P12`. Hasło zapisz jako `DISTRIBUTION_CERT_PASSWORD`.
4. Opcjonalnie utwórz w **Profiles** profil **App Store Connect** dla `pl.rauls` powiązany z tym certyfikatem, pobierz go, zakoduj `base64 -i RAU7S.mobileprovision | pbcopy` i zapisz jako `DISTRIBUTION_PROFILE`. Po odnowieniu certyfikatu lub zmianie uprawnień aplikacji wygeneruj profil ponownie.
5. Usuń niepotrzebne certyfikaty „RAU7S CI” pozostałe po starych przebiegach. Stały certyfikat odnawiasz raz w roku: powtórz kroki 1–4.

## Wybór Xcode

Oba workflow używają [obrazu xcode-27](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) i wskazują `/Applications/Xcode_27.app/Contents/Developer`. Przed kompilacją wypisują `xcodebuild -version` i `xcodebuild -showsdks`. Wersje SDK urządzenia i symulatora muszą wynosić 27.0. Brak wskazanej wersji zatrzymuje zadanie. Po eksporcie skrypt weryfikuje wartość `DTSDKName` w IPA przed przekazaniem pliku do Apple. W `project.yml` minimalny system pozostaje na poziomie iOS 17.0, co pozwala instalować aplikację na starszych urządzeniach.

## Jak przebiega publikacja

[Skrypt](../tools/testflight.py) używa Pythona 3, OpenSSL, narzędzi macOS i Xcode. Workflow generuje projekt przez XcodeGen, pobiera zależności Swift Package Manager, uruchamia testy Swift i pobiera przez API do 200 ostatnich buildów iOS. Pierwszy otrzymuje numer `1`. Kolejne otrzymują o jeden więcej od największego pierwszego członu numeru w pobranej historii. Skrypt przekazuje numer do `CURRENT_PROJECT_VERSION` i sprawdza gotowy plik IPA przed wysyłką. Wersję marketingową zmienisz w `MARKETING_VERSION` w `project.yml`.

Skrypt nie tworzy certyfikatów. Dekoduje stały `.p12` z sekretów, importuje go do tymczasowego pęku kluczy runnera i sprawdza, że to ten sam certyfikat, który jest aktywny w zespole Apple. Profil pochodzi z sekretu `DISTRIBUTION_PROFILE` albo jest tworzony przez App Store Connect API (typ `IOS_APP_STORE`) pod ten stały certyfikat. Skrypt odczytuje Team ID z profilu. Runner archiwizuje aplikację przez `xcodebuild`, eksportuje IPA i wysyła ją przez `xcrun altool`. Pliki podpisu i IPA pozostają na maszynie wykonującej zadanie do czasu posprzątania katalogu tymczasowego.

## Bezpieczne sprzątanie

Stały certyfikat nigdy nie jest usuwany ani unieważniany. Po zakończeniu przetwarzania przez Apple (`VALID`, `INVALID` lub `FAILED`) skrypt usuwa wyłącznie tymczasowy profil utworzony przez dany przebieg (nie dotyczy stałego profilu z sekretu). Sprzątanie następuje również przy błędzie przed rozpoczęciem wysyłki.

Jeśli stan wysyłki jest nieznany lub przetwarzanie trwa ponad 30 minut, skrypt pozostawia zasoby po stronie Apple. Po anulowaniu zadania lub ostrzeżeniu o sprzątaniu sprawdź stan buildu i identyfikatory z wpisów `Created` w logu Actions. Kiedy Apple zakończy przetwarzanie albo potwierdzisz brak wysyłki, usuń wyłącznie pozostały tymczasowy profil „RAU7S CI …” w **Certificates, Identifiers & Profiles**. Przed ponowną publikacją sprawdź, czy przesłany numer buildu jest już widoczny w TestFlight.

## Dystrybucja do testerów

Po przetworzeniu builda `tools/testflight.py` dodaje go do grupy TestFlight o nazwie z zmiennej `TESTFLIGHT_GROUP` (domyślnie `First`), więc testerzy tej grupy widzą go bez ręcznego kroku w App Store Connect. Puste `TESTFLIGHT_GROUP` wyłącza ten krok. Gdy grupy nie da się znaleźć albo Apple odrzuci dodanie, workflow tylko ostrzega (`::warning::`) i nie kończy się błędem, bo sam build jest już przyjęty.
