# RAU7S w TestFlight

Każdy push do `main` uruchamia [workflow TestFlight](../.github/workflows/testflight.yml) na `macos-latest`. GitHub kolejkuje publikacje. Po udanym przebiegu build znajdziesz w **App Store Connect → RAU7S → TestFlight**. Grupy testerów i ewentualną recenzję zewnętrzną konfigurujesz w App Store Connect.

## Pierwsza konfiguracja

1. W aktywnym zespole Apple Developer Program zarejestruj jawny identyfikator aplikacji iOS `com.rau7s.app`. Jeżeli jest zajęty, wybierz własny i ustaw go w `PRODUCT_BUNDLE_IDENTIFIER` w [project.yml](../project.yml). Skrypt odczytuje identyfikator z ustawień projektu.
2. W App Store Connect utwórz rekord aplikacji iOS z tym samym identyfikatorem. Upewnij się, że zespół zaakceptował wymagane umowy i ma wolne miejsce na jeden certyfikat **Apple Distribution**.
3. W **Users and Access → Integrations → App Store Connect API → Team Keys** utwórz klucz zespołu z rolą **Admin**. Skrypt potrzebuje dostępu do certyfikatów i profili oraz prawa wysyłania buildów. Zachowaj pobrany plik `.p8` poza katalogiem repozytorium.
4. W repozytorium GitHub otwórz **Settings → Secrets and variables → Actions** i dodaj trzy sekrety repozytorium. Chroń gałąź `main` przed niezaufanymi zmianami kodu i workflow.

| Sekret | Wartość |
| --- | --- |
| `ASC_KEY_ID` | Key ID klucza zespołu |
| `ASC_ISSUER_ID` | Issuer ID z App Store Connect |
| `ASC_KEY_P8` | Pełna, wielowierszowa zawartość pliku `.p8` wraz z liniami BEGIN i END, bez dodatkowego kodowania |

## Jak przebiega publikacja

[Skrypt](../tools/testflight.py) używa Pythona 3, OpenSSL, narzędzi macOS i Xcode. Workflow generuje projekt przez XcodeGen, a następnie pobiera przez API do 200 ostatnich buildów iOS. Pierwszy otrzymuje numer `1`. Kolejne otrzymują o jeden więcej od największego pierwszego członu numeru w pobranej historii. Skrypt przekazuje numer do `CURRENT_PROJECT_VERSION` i sprawdza gotowy plik IPA przed wysyłką. Wersję marketingową zmienisz w `MARKETING_VERSION` w `project.yml`.

Runner tworzy nowy klucz RSA i żądanie podpisania certyfikatu. App Store Connect API wystawia certyfikat dystrybucyjny i profil `IOS_APP_STORE`. Skrypt odczytuje Team ID z profilu. Przejściowy plik `.p12` służy wyłącznie do lokalnego importu do tymczasowego pęku kluczy. Runner archiwizuje aplikację przez `xcodebuild`, eksportuje IPA i wysyła ją przez `xcrun altool`. Pliki podpisu i IPA pozostają na maszynie wykonującej zadanie do czasu posprzątania katalogu tymczasowego.

## Bezpieczne sprzątanie

Po zakończeniu przetwarzania przez Apple (`VALID`, `INVALID` lub `FAILED`) skrypt usuwa profil i unieważnia wyłącznie certyfikat utworzony przez dany przebieg. TestFlight dystrybuuje przetworzoną aplikację z podpisem Apple. Sprzątanie następuje również przy błędzie przed rozpoczęciem wysyłki. Skrypt nie zwalnia miejsca kosztem istniejących certyfikatów zespołu.

Jeśli stan wysyłki jest nieznany lub przetwarzanie trwa ponad 30 minut, skrypt pozostawia zasoby po stronie Apple. Po anulowaniu zadania lub ostrzeżeniu o sprzątaniu sprawdź stan buildu i identyfikatory z wpisów `Created` w logu Actions. Kiedy Apple zakończy przetwarzanie albo potwierdzisz brak wysyłki, usuń wyłącznie pozostałości tego przebiegu w **Certificates, Identifiers & Profiles**. Przed ponowną publikacją sprawdź, czy przesłany numer buildu jest już widoczny w TestFlight.
