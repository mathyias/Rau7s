# RAU7S • podłączenie Firebase do TestFlight

Identyfikator aplikacji to **`pl.rauls`**. Ten sam identyfikator musi być w Apple Developer, App Store Connect, `project.yml` i konfiguracji aplikacji Apple w Firebase. Do testu potrzebujesz dwóch kont użytkowników i jednej instalacji z konfiguracją Firebase na każdym urządzeniu.

[Firebase Console](https://console.firebase.google.com/) · [Sekrety GitHub](https://github.com/mathyias/Rau7s/settings/secrets/actions) · [TestFlight w Actions](https://github.com/mathyias/Rau7s/actions/workflows/testflight.yml)

## 1. Projekt i aplikacja Apple

1. W Firebase Console kliknij **Create a project** lub otwórz istniejący projekt. Nadaj nazwę. Google Analytics jest opcjonalne i aplikacja nie dołącza modułu Analytics.
2. Na stronie **Project Overview** wybierz **Add app → iOS+** (ikona Apple). Wpisz `pl.rauls` w **Apple bundle ID**, `RAU7S` w nazwie oraz opcjonalnie `6846598149` w polu App Store ID. Kliknij **Register app**. Jeśli aplikacja z tym identyfikatorem już istnieje, wybierz ją w ustawieniach projektu.
3. Zaczekaj z pobieraniem ostatecznego pliku do utworzenia zasobnika Storage w kroku 4. Kreator możesz zakończyć. Konfigurację SDK i inicjalizację w kodzie zawiera repozytorium.

## 2. Logowanie

1. Otwórz **Build → Authentication → Get started → Sign-in method**.
2. Kliknij **Add new provider → Email/Password**, włącz pierwszą opcję **Email/Password** i kliknij **Save**. Opcja linków bez hasła nie jest wymagana.
3. W **Templates → Password reset** sprawdź nazwę nadawcy, język i adres pomocy technicznej. W **Settings → Password policy** możesz wymusić silniejsze hasła. Aplikacja sprawdza minimum sześciu znaków, ostateczną politykę egzekwuje Firebase.
4. Adres e-mail i hasło obsługuje Firebase Auth. Dokument profilu publicznego nie zawiera tych pól. Po przerwaniu rejestracji zaloguj się ponownie i dokończ profil.

## 3. Baza Firestore

1. Wybierz **Build → Firestore Database → Create database**. Wybierz edycję Standard, bazę **`(default)`**, region blisko użytkowników i tryb produkcyjny. Region trudno później zmienić. Dla danych użytkowników UE rozważ region w UE.
2. Wejdź w **Firestore Database → Rules**, wklej całą zawartość [firestore.rules](firestore.rules) i kliknij **Publish**. W istniejącym współdzielonym projekcie najpierw porównaj reguły i zachowaj polityki innych aplikacji. Najprościej użyć odrębnego projektu RAU7S.
3. Kolekcje powstają przy pierwszym zapisie. Wystarczą domyślne indeksy pojedynczych pól. Zachowaj indeksowanie `posts.published` i `comments.created`.

## 4. Zdjęcia i klatki

1. Otwórz **Build → Storage → Get started**. W razie wymogu konsoli przejdź na rozliczany za użycie plan **Blaze** i podłącz konto rozliczeniowe. Ustaw alerty budżetowe w Google Cloud Billing. Alerty nie ograniczają automatycznie kosztów.
2. Utwórz domyślny zasobnik w odpowiednim regionie w trybie produkcyjnym. Nie przyznawaj publicznego odczytu całemu zasobnikowi.
3. W **Storage → Rules** wklej [storage.rules](storage.rules) i kliknij **Publish**. Przyjmij prośbę o przyznanie Firebase Storage dostępu do odczytu dokumentów Cloud Firestore potrzebnego do sprawdzania reguł. Reguły korzystają z bazy `(default)`. Odczyty sprawdzające post i zgodę znajomego mogą być płatne.
4. Wróć do **zębatka → Project settings → General → Your apps → pl.rauls**. Pobierz aktualny **GoogleService-Info.plist**. Sprawdź, czy pola `BUNDLE_ID`, `PROJECT_ID`, `GOOGLE_APP_ID`, `GCM_SENDER_ID`, `API_KEY` i `STORAGE_BUCKET` są obecne. Jeśli brakuje zasobnika, po zakończeniu inicjalizacji Storage pobierz plik ponownie.

### Alternatywne wdrożenie reguł przez CLI

Po sprawdzeniu identyfikatora projektu i dotychczasowych reguł możesz opublikować oba pliki z katalogu repozytorium. Użyj uprawnień użytkownika upoważnionego do zmiany reguł.

```bash
npm install -g firebase-tools
firebase login
firebase projects:list
firebase deploy --only firestore:rules,storage --project TWOJ_PROJECT_ID
```

GitHub Actions testuje reguły na emulatorach. Wysyłka aplikacji na TestFlight nie publikuje reguł w Twoim projekcie Google.

## 5. Konfiguracja kompilacji

### GitHub Actions

1. Skopiuj pełny tekst XML pobranego pliku, łącznie z deklaracją XML i końcowym tagiem `</plist>`. Na Macu możesz użyć poniższych poleceń.

   ```bash
   plutil -lint ~/Downloads/GoogleService-Info.plist
   pbcopy < ~/Downloads/GoogleService-Info.plist
   ```

2. Otwórz w repozytorium **Settings → Secrets and variables → Actions → New repository secret**. W polu **Name** wpisz dokładnie `GOOGLE_SERVICE_INFO_PLIST`, w polu **Secret** wklej zawartość schowka, zatwierdź **Add secret**. Przy aktualizacji istniejącego sekretu użyj **Update**. Zachowaj podziały wierszy. Pomiń kodowanie Base64 i dodatkowe cudzysłowy.
3. Zachowaj sekrety Apple `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` zgodnie z [instrukcją TestFlight](docs/TestFlight.md). Nie przesyłaj klucza prywatnego konta usługi, pliku Firebase Admin ani tokenów logowania.
4. Wybierz **Actions → TestFlight → Run workflow → main → Run workflow**. Można też wypchnąć commit na `main`. Samo dodanie sekretu nie zmienia już przesłanej IPA. Po zmianie sekretu rozpocznij nowy przebieg.
5. W **Summary** sprawdź komunikat **Firebase client configured for pl.rauls** i wybrane SDK. Runner zapisuje treść sekretu w `RAU7S/GoogleService-Info.plist` przed XcodeGen. Brak sekretu, nieprawidłowy XML, zły Bundle ID lub brak wymaganych pól zatrzymują wydanie. Po eksporcie skrypt sprawdza, czy IPA zawiera dokładnie jeden zgodny plik w katalogu aplikacji. W logu wystąpi komunikat **Firebase configuration verified in IPA**. Przy starcie aplikacji `FirebaseApp.configure()` odczytuje ten zasób.
6. Po sukcesie otwórz [App Store Connect](https://appstoreconnect.apple.com/apps/6846598149/testflight/ios), wybierz nowy numer buildu i właściwą grupę testerów. Instalacja starszego buildu nie pobiera późniejszych ustawień.

### Lokalny Mac

Umieść plik pod dokładną nazwą `RAU7S/GoogleService-Info.plist` obok `Info.plist`, przed uruchomieniem `xcodegen generate`. Uruchom `./tools/build.sh`. Po zmianie pliku wygeneruj projekt ponownie. Git ignoruje konfigurację. XcodeGen instaluje pakiet Firebase przez Swift Package Manager. Przy braku pliku aplikacja proponuje korzystanie z dotychczasowych profili lokalnych. Te zdjęcia nie są automatycznie wysyłane do chmury.

Plik klienta trafia do paczki aplikacji. Zabezpieczenia zapewniają uwierzytelnienie i reguły usług. Nie umieszczaj w nim żadnych dodatkowych poświadczeń administracyjnych.

## 6. Schemat i prawa dostępu

| Ścieżka | Zawartość i zasady |
|---|---|
| `users/{uid}` | Nazwa, unikatowy identyfikator, bio i opcjonalne ID własnego zdjęcia. Odczyt po zalogowaniu. |
| `handles/{handle}` | Rezerwacja identyfikatora razem z profilem w jednym zapisie atomowym. |
| `users/{uid}/edges/{other}` | Dwa kierunki zaproszenia. Akceptuje wyłącznie odbiorca. Pole `share` ustala właściciel danego kierunku. |
| `users/{uid}/saved/{postID}` | Prywatne zakładki użytkownika. |
| `posts/{postID}` | Autor, opis, czas serwera, wersja zdjęcia, polubienia i `privateFilm`. Widoczność zdjęcia głównego obejmuje zalogowanych użytkowników. |
| `posts/{postID}/comments/{id}` | Komentarze. Usuwa autor komentarza lub właściciel posta. |
| `media/{uid}/{postID}/public_{revision}.jpg` | Opublikowana wersja zdjęcia. Udostępnianie przekazuje obraz, bez adresu pliku w Storage. |
| `media/{uid}/{postID}/frame0.jpg` … `frame4.jpg` | Cztery klatki dla uprawnionych osób. Środkowa `frame2.jpg` jest oryginałem do edycji tylko dla autora. |

Klisza znajomego wymaga jednocześnie zaakceptowanej relacji, zgody autora dla odbiorcy i wyłączonego ustawienia „tylko dla siebie” dla tego posta. Cofnięcie zgody blokuje kolejne odczyty. Kopie wcześniej zapisane przez odbiorcę, np. zrzuty ekranu, pozostają poza kontrolą aplikacji. Nie twórz publicznych linków pobierania ani tokenów dla klatek.

## 7. Sprawdzenie

1. Uruchom `./Tests/Firebase/run.sh` (Node.js 22, npm, Java 21) albo **Actions → Firebase rules**. Test korzysta z lokalnych emulatorów i identyfikatora `demo-rau7s`. Nie wymaga sekretów. Obejmuje odmowę odczytu cudzych klatek przed akceptacją oraz po cofnięciu zgody.
2. W nowym buildzie załóż konta A i B z różnymi nazwami. Możesz użyć dwóch urządzeń lub wylogować się przez ikonę w zakładce Profil. W konsoli sprawdź **Authentication → Users** i **Firestore → Data → users**.
3. Jako A opublikuj zdjęcie. Sprawdź sześć plików JPEG w **Storage → Files**. Jako B zobaczysz tylko zdjęcie główne. Polub je i dodaj komentarz.
4. Wyślij zaproszenie z B do A. Dopiero po akceptacji przez A konto B ma otrzymać dostęp do klatek −2, −1, +1, +2. Jako A ukryj klisze dla B, przywróć je i osobno ukryj jedną publikację. Sprawdź efekt na B. Usuń znajomość i sprawdź ponownie.
5. Przetestuj reset hasła i ponowne logowanie. Błąd uprawnień przy profilu zwykle wymaga sprawdzenia reguł Firestore, a przy samych obrazach także domyślnego zasobnika i połączenia reguł Storage z Firestore.

Przed dystrybucją publiczną przejrzyj ustawienia rozliczeń, zasady prywatności, etykiety App Privacy, retencję oraz procedury usuwania kont i moderacji. Na większą skalę zaplanuj stronicowanie publicznego katalogu użytkowników i postów oraz serwerowe sprzątanie osieroconych plików po przerwanym przesłaniu.
