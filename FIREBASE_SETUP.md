# Trendy • podłączenie Firebase do TestFlight

Identyfikator aplikacji to **`pl.rauls`**. Ten sam identyfikator musi być w Apple Developer, App Store Connect, `project.yml` i konfiguracji aplikacji Apple w Firebase. Do testu potrzebujesz dwóch kont użytkowników i jednej instalacji z konfiguracją Firebase na każdym urządzeniu.

[Firebase Console](https://console.firebase.google.com/) · [Sekrety GitHub](https://github.com/mathyias/Rau7s/settings/secrets/actions) · [TestFlight w Actions](https://github.com/mathyias/Rau7s/actions/workflows/testflight.yml)

## 1. Projekt i aplikacja Apple

1. W Firebase Console kliknij **Create a project** lub otwórz istniejący projekt. Nadaj nazwę. Google Analytics jest opcjonalne i aplikacja nie dołącza modułu Analytics.
2. Na stronie **Project Overview** wybierz **Add app → iOS+** (ikona Apple). Wpisz `pl.rauls` w **Apple bundle ID**, `RAU7S` w nazwie oraz opcjonalnie `6846598149` w polu App Store ID. Kliknij **Register app**. Jeśli aplikacja z tym identyfikatorem już istnieje, wybierz ją w ustawieniach projektu.
3. Zaczekaj z pobieraniem ostatecznego pliku do utworzenia zasobnika Storage w kroku 4. Kreator możesz zakończyć. Konfigurację SDK i inicjalizację w kodzie zawiera repozytorium.

## 2. Logowanie

1. Otwórz **Build → Authentication → Get started → Sign-in method**.
2. Kliknij **Add new provider → Email/Password**, włącz pierwszą opcję **Email/Password** i kliknij **Save**. Opcja linków bez hasła nie jest wymagana.
3. Kliknij **Add new provider → Google**, włącz przełącznik, wybierz adres pomocy i kliknij **Save**. Firebase tworzy wtedy identyfikator klienta iOS. Aplikacja bierze go z `GoogleClientID` w `RAU7S/Info.plist` albo z `CLIENT_ID` w pliku Firebase. Bez niego przycisk Google się nie pokazuje.
4. W **Templates → Password reset** sprawdź nazwę nadawcy, język i adres pomocy technicznej. W **Settings → Password policy** możesz wymusić silniejsze hasła. Aplikacja sprawdza minimum sześciu znaków, ostateczną politykę egzekwuje Firebase.
5. Adres e-mail i hasło obsługuje Firebase Auth. Dokument profilu publicznego nie zawiera tych pól. Po przerwaniu rejestracji zaloguj się ponownie i dokończ profil.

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

Umieść plik pod dokładną nazwą `RAU7S/GoogleService-Info.plist` obok `Info.plist`, przed uruchomieniem `xcodegen generate`. Uruchom `./tools/build.sh`. Po zmianie pliku wygeneruj projekt ponownie. Git ignoruje konfigurację. XcodeGen instaluje pakiet Firebase przez Swift Package Manager. Bez pliku aplikacja pokazuje komunikat o braku konfiguracji konta i nie można się zalogować.

Plik klienta trafia do paczki aplikacji. Zabezpieczenia zapewniają uwierzytelnienie i reguły usług. Nie umieszczaj w nim żadnych dodatkowych poświadczeń administracyjnych.

## 6. Schemat i prawa dostępu

| Ścieżka | Zawartość i zasady |
|---|---|
| `users/{uid}` | Nazwa (zmienia się swobodnie), unikatowy identyfikator `handle` (zmiana raz na 30 dni, `handleChanged` ustawia serwer), bio, opcjonalne ID własnego zdjęcia albo plik zdjęcia profilowego wybranego z galerii (`avatarFile`, w Storage pod `avatars/{uid}/`) oraz ustawienia: `invites` (`everyone`/`nobody`) i `messages` (`everyone`/`friends`/`nobody`). Odczyt po zalogowaniu. |
| `handles/{handle}` | Rezerwacja identyfikatora razem z profilem w jednym zapisie atomowym. |
| `users/{uid}/edges/{other}` | Dwa kierunki zaproszenia. Akceptuje wyłącznie odbiorca. Pole `status` to `sent`, `incoming` lub `friend`. Dokument nie ma przełączników dostępu. |
| `users/{uid}/blocks/{other}` | Lista zablokowanych osób, widoczna tylko dla właściciela. Blokada zatrzymuje zaproszenia i wiadomości w obu kierunkach. |
| `users/{uid}/notifications/{id}` | Powiadomienia (wiadomość, zaproszenie, przyjęcie, komentarz, odpowiedź, polubienie). Tworzą je wyłącznie funkcje Cloud Functions. Właściciel czyta, oznacza jako przeczytane i usuwa. |
| `users/{uid}/devices/{token}` | Tokeny push urządzeń właściciela i język urządzenia (`lang`), w którym wysyłane są powiadomienia. |
| `users/{uid}/saved/{postID}` | Prywatne zakładki użytkownika. |
| `posts/{postID}` | Autor, opis, czas serwera, wersja zdjęcia, polubienia, muzyka, film oraz `challenge` (pierwszy post trendu, na który ten odpowiada). Widzą go wszyscy zalogowani. Liczbę komentarzy i ich podgląd dopisują funkcje. |
| `posts/{postID}/comments/{id}` | Komentarze i odpowiedzi (pole `parent` wskazuje komentarz główny, bez zagnieżdżania). Usuwa autor komentarza, właściciel posta lub autor komentarza nadrzędnego. |
| `sounds/{id}` | Dźwięk dodany przez użytkownika: autor, nazwa, długość (1–15 s), liczba postów innych osób (`uses`) i `hidden`. Dwa ostatnie pola zmienia tylko serwer. |
| `soundQuota/{uid}` | Licznik dzienny: najwyżej 5 nowych dźwięków na osobę. Każdy dźwięk jest liczony w tym samym zapisie, w którym powstaje. |
| `threads/{a_b}` | Rozmowa dwóch osób, identyfikator to ich ID w kolejności alfabetycznej. Znajomi piszą od razu (`status` `open`). Pozostali wysyłają prośbę (`request`), którą odbiorca akceptuje (`open`) albo odrzuca (`declined`). Odbiorca ustawieniem `messages` decyduje, kto może zacząć rozmowę. |
| `threads/{a_b}/messages/{id}` | Wiadomości. Czyta je tylko dwoje uczestników, usuwa tylko autor. Tekst do 2000 znaków. |
| `media/{uid}/{postID}/public_{revision}.jpg` | Opublikowana wersja zdjęcia. Udostępnianie przekazuje obraz, bez adresu pliku w Storage. |
| `media/{uid}/{postID}/film_{revision}.mp4` | Film do 15 s po edycji (1080 × 1350, do 20 MB). Widzą go wszyscy zalogowani, tak jak zdjęcie główne, które jest wtedy jego pierwszym kadrem. |
| `sounds/{uid}/{id}.m4a` | Nagranie dźwięku, do 1 MB. Przyjmowane dopiero, gdy istnieje jego dokument. Po ukryciu dźwięku nikt go nie pobierze. |
| `media/{uid}/{postID}/live.mp4`, `frame0.jpg` … `frame4.jpg` | Tylko starsze posty: chwila wokół zdjęcia. Aplikacja już jej nie pokazuje; dostęp mają autor i jego znajomi, a pliki znikają razem z postem. |

Nie twórz publicznych linków pobierania ani tokenów dla plików w Storage.

## 7. Sprawdzenie

1. Uruchom `./Tests/Firebase/run.sh` (Node.js 22, npm, Java 21) albo **Actions → Firebase rules**. Test korzysta z lokalnych emulatorów i identyfikatora `demo-rau7s`. Nie wymaga sekretów. Obejmuje posty, trendy, dźwięki z limitami, wiadomości i pliki.
2. W nowym buildzie załóż konta A i B z różnymi nazwami. Możesz użyć dwóch urządzeń lub wylogować się przez ikonę w zakładce Profil. W konsoli sprawdź **Authentication → Users** i **Firestore → Data → users**.
3. Jako A opublikuj zdjęcie z muzyką. Jako B polub je, skomentuj i stuknij **Trenduj**. Po publikacji oba posty mają tworzyć trend, a A dostaje powiadomienie.
4. Jako B dodaj własny dźwięk (studio → Muzyka → Dźwięki) i użyj go w poście. Sprawdź, czy A go słyszy i może wybrać „Użyj tego dźwięku”.
5. Przetestuj reset hasła i ponowne logowanie. Błąd uprawnień przy profilu zwykle wymaga sprawdzenia reguł Firestore, a przy samych obrazach także domyślnego zasobnika i połączenia reguł Storage z Firestore.

Przed dystrybucją publiczną przejrzyj ustawienia rozliczeń, zasady prywatności, etykiety App Privacy, retencję oraz procedury usuwania kont i moderacji. Na większą skalę zaplanuj stronicowanie publicznego katalogu użytkowników i postów oraz serwerowe sprzątanie osieroconych plików po przerwanym przesłaniu.


## 8. Reguły do wklejenia w konsoli

W projekcie przeznaczonym wyłącznie dla Trendy zastąp reguły trybu testowego w obu usługach. Kliknij **Publish** osobno w każdej zakładce. W Storage zezwól na odczyt bazy Firestore przez usługę reguł. Sprawdź dostęp na dwóch kontach zgodnie z sekcją 7.

### Firestore Database → Rules

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    function signedIn() {
      return request.auth != null;
    }
    function self(uid) {
      return signedIn() && request.auth.uid == uid;
    }
    function uuid(id) {
      return id is string && id.matches('^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$');
    }
    function profile(uid) {
      return /databases/$(database)/documents/users/$(uid);
    }
    // Recipients can switch invitations off in their settings; the default is open.
    function acceptsInvites(uid) {
      return get(profile(uid)).data.get('invites', 'everyone') != 'nobody';
    }
    // Blocking is one-sided and stored under the blocker. Both directions stop invitations and messages.
    function blocked(owner, who) {
      return exists(/databases/$(database)/documents/users/$(owner)/blocks/$(who));
    }
    function handleIndex(name) {
      return /databases/$(database)/documents/handles/$(name);
    }
    function edge(uid, other) {
      return /databases/$(database)/documents/users/$(uid)/edges/$(other);
    }
    function sound(id) {
      return /databases/$(database)/documents/sounds/$(id);
    }
    function soundQuota(uid) {
      return /databases/$(database)/documents/soundQuota/$(uid);
    }
    function post(id) {
      return /databases/$(database)/documents/posts/$(id);
    }

    // Asked of the owner's own list, so taking somebody off it closes everything at once.
    function friendOf(owner) {
      return get(edge(owner, request.auth.uid)).data.status == 'friend';
    }
    // A post is for everybody or for the friends of its author.
    function open(p) {
      return p.audience == 'all' || self(p.author) || (p.audience != 'held' && friendOf(p.author));
    }
    function closed(uid) {
      return getAfter(profile(uid)).data.get('private', false);
    }

    // What a post and a Drop have in common.
    // The song of a post: its name in the app, the second its fragment starts at, and whether its words are shown.
    function validMusic() {
      let d = request.resource.data;
      return !('music' in d) || (d.music is map && d.music.keys().hasAll(['song', 'start', 'words'])
        && d.music.song is string && d.music.start is number && d.music.start >= 0 && d.music.start < 3600
        && d.music.words is bool
        && validWords(d.music)
        && ((d.music.keys().hasOnly(['song', 'start', 'words', 'x', 'y', 'style', 'font', 'size', 'span', 'spots']) && d.music.song.matches('^[a-z0-9]{1,40}$'))
          || validTrack(d.music) || validSound(d.music) || validApple(d.music)));
    }
    // Where on the picture the words run and how they look.
    function validWords(m) {
      return (!('x' in m) || (m.x is number && m.x >= 0 && m.x <= 1)) && (!('y' in m) || (m.y is number && m.y >= 0 && m.y <= 1))
        && (!('style' in m) || (m.style is int && m.style >= 0 && m.style <= 6))
        && (!('font' in m) || (m.font is int && m.font >= 0 && m.font <= 9))
        && (!('size' in m) || (m.size is number && m.size >= 0.5 && m.size <= 2.2))
        // A place for every line, so that none lies on the person: a row of numbers for each.
        && (!('spots' in m) || (m.spots is string && m.spots.size() <= 2000 && m.spots.matches('^[0-9. \\n]*$')))
        // How many seconds of the song go round.
        && (!('span' in m) || (m.span is number && m.span >= 5 && m.span <= 30));
    }
    // A song of Apple's catalogue: its open preview, only from Apple's own server, and the words of the fragment.
    function validApple(m) {
      return m.keys().hasOnly(['song', 'start', 'words', 'x', 'y', 'style', 'font', 'size', 'span', 'spots', 'title', 'artist', 'preview', 'cover', 'lyrics', 'shift'])
        && m.keys().hasAll(['title', 'artist', 'preview']) && m.song.matches('^[0-9]{1,20}$') && m.start <= 30
        && m.title is string && m.title.size() > 0 && m.title.size() <= 240
        && m.artist is string && m.artist.size() > 0 && m.artist.size() <= 240
        && m.preview is string && m.preview.size() <= 400
        && m.preview.matches('^https://audio-ssl[.]itunes[.]apple[.]com/[^\\s]+[.]m4a$')
        && (!('cover' in m) || (m.cover is string && m.cover.size() <= 400
          && m.cover.matches('^https://is[0-9]-ssl[.]mzstatic[.]com/[^\\s]+[.]jpg$')))
        && (!('lyrics' in m) || (m.lyrics is string && m.lyrics.size() <= 2000))
        && (!('shift' in m) || (m.shift is number && m.shift >= 0 && m.shift <= 3000));
    }
    // A song of Audius: how the post names it, and its page there as a path, so that it can lead nowhere else.
    function validTrack(m) {
      return m.keys().hasOnly(['song', 'start', 'words', 'title', 'artist', 'link', 'length'])
        && m.keys().hasAll(['title', 'artist', 'link', 'length']) && m.song.matches('^[A-Za-z0-9]{1,40}$')
        && m.title is string && m.title.size() > 0 && m.title.size() <= 240
        && m.artist is string && m.artist.size() > 0 && m.artist.size() <= 240
        && m.link is string && m.link.size() <= 300 && m.link.matches('^/[^/\\s][^\\s]*$')
        && m.length is number && m.length >= 15 && m.length <= 900;
    }
    // A sound that somebody added: how the post names it and whose it is.
    function validSound(m) {
      return m.keys().hasOnly(['song', 'start', 'words', 'title', 'artist', 'owner', 'length'])
        && m.keys().hasAll(['title', 'artist', 'owner', 'length']) && uuid(m.song) && m.start == 0 && !m.words
        && m.title is string && m.title.size() > 0 && m.title.size() <= 40
        && m.artist is string && m.artist.size() > 0 && m.artist.size() <= 60
        && m.owner is string && m.length is number && m.length > 0 && m.length <= 15;
    }
    // The songs of Apple can be turned off for everybody from the admin page.
    function appleAllowed() {
      let d = request.resource.data;
      let switches = /databases/$(database)/documents/config/music;
      return !('music' in d) || !('preview' in d.music) || !exists(switches) || get(switches).data.apple != false;
    }
    // Looked up only when the post is made: its caption can still be changed after the sound is gone.
    function soundExists() {
      let d = request.resource.data;
      return !('music' in d) || !('owner' in d.music) || (exists(sound(d.music.song))
        && get(sound(d.music.song)).data.author == d.music.owner && !get(sound(d.music.song)).data.hidden
        && get(sound(d.music.song)).data.name == d.music.title && get(sound(d.music.song)).data.length == d.music.length);
    }
    // A film: how long it is and whether it has a sound. The film itself is in Storage.
    function validFilm() {
      let d = request.resource.data;
      return !('film' in d) || (d.film is map && d.film.keys().hasOnly(['length', 'sound'])
        && d.film.keys().hasAll(['length', 'sound']) && d.film.length is number && d.film.length > 0
        && d.film.length <= 30 && d.film.sound is bool);
    }
    // Nothing of a private account can be for everybody.
    function validAudience() {
      let d = request.resource.data;
      return d.audience == 'friends' || (d.audience == 'all' && !closed(d.author));
    }

    // A comment or a message can be a GIF of KLIPY: only its address there, never a file from anywhere else.
    function validGif(d) {
      return !('gif' in d) || (d.gif is map && d.gif.keys().hasOnly(['slug', 'url', 'w', 'h'])
        && d.gif.slug is string && d.gif.slug.size() <= 300
        && d.gif.url is string && d.gif.url.size() <= 500 && d.gif.url.matches('https://static[0-9]*[.]klipy[.]com/.+')
        && d.gif.w is int && d.gif.w > 0 && d.gif.h is int && d.gif.h > 0);
    }

    // The name of a place its author has chosen, never where the phone is.
    function validPlace() {
      let d = request.resource.data;
      return !('place' in d) || (d.place is string && d.place.size() > 0 && d.place.size() <= 80);
    }

    // Public profiles never contain the Firebase Auth email or other private fields.
    match /users/{uid} {
      function validProfile() {
        let d = request.resource.data;
        return d.keys().hasOnly(['name', 'handle', 'bio', 'avatarPostID', 'avatarFile', 'nameChanged', 'handleChanged', 'invites', 'messages', 'private', 'friends', 'verified'])
          && d.name is string && d.name.size() > 0 && d.name.size() <= 50
          && d.handle is string && d.handle.matches('^[a-z0-9._]{1,30}$')
          && !(d.handle in ['.', '..']) && !d.handle.matches('^__.*__$')
          && getAfter(handleIndex(d.handle)).data.uid == uid
          && d.bio is string && d.bio.size() <= 160
          && (d.avatarPostID == '' ||
             (uuid(d.avatarPostID) && getAfter(post(d.avatarPostID)).data.author == uid))
          && (!('avatarFile' in d) || d.avatarFile == '' || uuid(d.avatarFile))
          && (!('invites' in d) || d.invites in ['everyone', 'nobody'])
          && (!('messages' in d) || d.messages in ['everyone', 'friends', 'nobody'])
          // A private account shows its posts to friends only; "friends" says who sees the list of friends.
          && (!('private' in d) || d.private is bool)
          && (!('friends' in d) || d.friends in ['everyone', 'friends', 'nobody']);
      }
      // The badge is given by the server only (functions/verify.js), and stands beside the name that was checked.
      function badgeRule() {
        let d = request.resource.data;
        let o = resource.data;
        return d.get('verified', null) == o.get('verified', null)
          && (o.get('verified', null) != 'yes' || (d.name == o.name && d.handle == o.handle));
      }
      // The name changes freely; the nickname (handle) once every 30 days. A change stamps the server time; any
      // other edit must leave the stamp exactly as it was. The old nameChanged stamp stays as it is.
      function handleRule() {
        let d = request.resource.data;
        let o = resource.data;
        return d.get('nameChanged', null) == o.get('nameChanged', null)
          && (d.handle == o.handle
            ? d.get('handleChanged', null) == o.get('handleChanged', null)
            : (d.get('handleChanged', null) == request.time
                && (!('handleChanged' in o) || request.time >= o.handleChanged + duration.value(30, 'd'))));
      }
      allow read: if signedIn();
      allow create: if self(uid) && validProfile()
        && !('nameChanged' in request.resource.data) && !('handleChanged' in request.resource.data)
        && !('verified' in request.resource.data);
      allow update: if self(uid) && validProfile() && handleRule() && badgeRule()
        && (request.resource.data.handle == resource.data.handle ||
            !existsAfter(handleIndex(resource.data.handle)));

      // Only the blocker reads and edits the list; rules elsewhere check it with exists().
      match /blocks/{other} {
        allow read: if self(uid);
        allow create: if self(uid) && uid != other
          && request.resource.data.keys().hasOnly(['created'])
          && request.resource.data.created == request.time;
        allow delete: if self(uid);
      }

      // Notifications are written by Cloud Functions only. The owner reads them, marks them
      // read (nothing else may change) and deletes them.
      match /notifications/{id} {
        allow read: if self(uid);
        allow update: if self(uid)
          && request.resource.data.diff(resource.data).affectedKeys().hasOnly(['read'])
          && request.resource.data.read is bool;
        allow delete: if self(uid);
      }

      // Push tokens of the owner's devices; the document id is the token.
      match /devices/{token} {
        allow read, delete: if self(uid);
        allow create: if self(uid) && request.resource.data.keys().hasOnly(['created', 'lang'])
          && request.resource.data.created == request.time
          && (!('lang' in request.resource.data) || request.resource.data.lang is string && request.resource.data.lang.size() <= 8);
        // Only the language of the device may change later: it picks the language of push messages.
        allow update: if self(uid) && request.resource.data.keys().hasOnly(['created', 'lang'])
          && request.resource.data.created == resource.data.created
          && request.resource.data.lang is string && request.resource.data.lang.size() <= 8;
      }

      // Which push messages the owner wants (functions/push.js reads it). Nobody else sees it.
      match /settings/push {
        allow read, delete: if self(uid);
        allow create, update: if self(uid) && validPush(request.resource.data);
        function validPush(d) {
          return d.keys().hasOnly(['off', 'friendsOnly', 'preview', 'sound', 'quiet', 'from', 'to', 'zone', 'paused'])
            && d.off is list && d.off.size() <= 11
            && d.off.hasOnly(['messages', 'requests', 'comments', 'replies', 'mentions', 'likes', 'challenge',
                              'takeover', 'invites', 'accepted', 'friendposts'])
            && d.friendsOnly is bool && d.preview is bool && d.sound is bool && d.quiet is bool
            && d.from is int && d.from >= 0 && d.from < 1440 && d.to is int && d.to >= 0 && d.to < 1440
            && d.zone is string && d.zone.size() <= 64
            && (!('paused' in d) || d.paused is timestamp);
        }
      }

      // An invitation creates two directed edges in one batch. Only its recipient
      // can convert both into a friendship. A friendship always unlocks RAULS frames.
      match /edges/{other} {
        function participant() {
          return self(uid) || self(other);
        }
        function validEdge() {
          let d = request.resource.data;
          return d.keys().hasOnly(['status']);
        }
        function invite() {
          let ours = request.resource.data;
          let theirs = getAfter(edge(other, uid)).data;
          return ((self(uid) && ours.status == 'sent' && theirs.status == 'incoming' && acceptsInvites(other)
                  && !blocked(other, uid) && !blocked(uid, other)) ||
                (self(other) && ours.status == 'incoming' && theirs.status == 'sent' && acceptsInvites(uid)
                  && !blocked(uid, other) && !blocked(other, uid)));
        }
        function accept() {
          let theirs = getAfter(edge(other, uid)).data;
          return request.resource.data.status == 'friend' && theirs.status == 'friend'
            && ((self(uid) && resource.data.status == 'incoming') ||
                (self(other) && resource.data.status == 'sent'));
        }
        // Others see friendships only, never open invitations. Without a choice, and for a private account, that is
        // for friends.
        function listShown() {
          let p = get(profile(uid)).data;
          let who = p.get('friends', 'friends');
          return who != 'nobody' && ((who == 'everyone' && !p.get('private', false)) || friendOf(uid));
        }
        allow list: if self(uid) || (signedIn() && resource.data.status == 'friend' && listShown());
        allow get: if participant();
        allow create: if uid != other && participant() && validEdge()
          && exists(profile(uid)) && exists(profile(other)) && invite();
        allow update: if participant() && validEdge() && accept();
        allow delete: if participant() && !existsAfter(edge(other, uid));
      }

      // What friends have put up (functions/home.js); only the server writes it.
      match /home/{id} {
        allow read: if self(uid);
      }
      match /saved/{id} {
        allow read, delete: if self(uid);
        allow create, update: if self(uid) && exists(post(id))
          && request.resource.data.keys().hasOnly(['postID'])
          && request.resource.data.postID == id;
      }
    }

    // The profile and handle index change together, including during renames.
    match /handles/{name} {
      allow get: if signedIn();
      allow create: if signedIn() && request.resource.data.keys().hasOnly(['uid'])
        && request.resource.data.uid == request.auth.uid
        && getAfter(profile(request.auth.uid)).data.handle == name
        // Nicks that would pass for ours.
        && (!name.matches('^(trendy|whostrendy|who.?s.?trendy|admin|administrator|support|official|moderator|help|security)$|^(trendy|whostrendy)[._].*|.*[._](trendy|whostrendy)$')
          || exists(/databases/$(database)/documents/admins/$(request.auth.uid)));
      allow delete: if self(resource.data.uid)
        && getAfter(profile(request.auth.uid)).data.handle != name;
    }

    match /posts/{id} {
      function validFields() {
        let d = request.resource.data;
        return (!('thumb' in d) || d.thumb is bool) && (!('live' in d) || d.live is bool)
          && validMusic() && validFilm() && validPlace() && validAudience()
          && d.caption is string && d.caption.size() <= 5000 && uuid(d.revision);
      }
      function friends(a, b) {
        return get(edge(a, b)).data.status == 'friend' && get(edge(b, a)).data.status == 'friend';
      }
      // A shared moment: the author names one friend, and only that friend can answer, within twenty minutes (the app
      // gives fifteen, the rest is for the upload).
      function validPartner() {
        let d = request.resource.data;
        return !('partner' in d) || (!('joint' in d) && d.partner is string && d.partner != d.author
          && friends(d.author, d.partner));
      }
      function validJoint() {
        let d = request.resource.data;
        return !('joint' in d) || (uuid(d.joint) && d.joint != id
          && get(post(d.joint)).data.get('partner', '') == d.author
          && request.time < get(post(d.joint)).data.published + duration.value(20, 'm'));
      }
      // An answer that competes with a post. It names the first post of the trend, never another answer.
      function validChallenge() {
        let d = request.resource.data;
        return !('challenge' in d) || (!('partner' in d) && !('joint' in d) && uuid(d.challenge) && d.challenge != id
          && d.audience == 'all' && get(post(d.challenge)).data.audience == 'all'
          && exists(post(d.challenge)) && !('challenge' in get(post(d.challenge)).data)
          && !('joint' in get(post(d.challenge)).data));
      }
      // The moment of the day carries the date of the day it is published on.
      function validMoment() {
        let d = request.resource.data;
        return !('moment' in d) || d.moment
          == request.time.year() * 10000 + request.time.month() * 100 + request.time.day();
      }
      // The server adds the number of comments and a few of them to a post, so an edit looks at what changes, not at
      // everything the post has.
      function edit() {
        return self(resource.data.author)
          // One held back by the back office can be deleted, not opened again by its author.
          && resource.data.audience != 'held'
          && request.resource.data.diff(resource.data).affectedKeys().hasOnly(['caption', 'revision', 'thumb', 'audience', 'closed', 'place'])
          && request.resource.data.get('closed', false) is bool
          && validFields();
      }
      allow read: if signedIn() && open(resource.data);
      allow create: if signedIn() && uuid(id) && validFields()
        && request.resource.data.keys().hasOnly(['author', 'caption', 'published', 'revision', 'likedBy', 'thumb',
          'partner', 'joint', 'challenge', 'moment', 'live', 'music', 'film', 'audience', 'place'])
        && soundExists() && appleAllowed() && validPartner() && validJoint() && validChallenge() && validMoment() && exists(profile(request.auth.uid))
        && self(request.resource.data.author) && request.resource.data.likedBy == []
        && request.resource.data.published == request.time;
      allow update: if signedIn() && edit();
      allow delete: if self(resource.data.author);

      // Hearts lie one by one: everybody writes and sees only their own. The numbers on the post come from the server.
      match /likes/{uid} {
        allow get: if self(uid);
        allow create: if self(uid) && open(get(post(id)).data)
          && request.resource.data.keys().hasOnly(['uid', 'at'])
          && request.resource.data.uid == uid && request.resource.data.at == request.time;
        allow delete: if self(uid);
      }

      // The comments under this post that somebody has given a heart: one list, read and written by that person alone.
      // The numbers on the comments come from the server.
      match /commentLikes/{uid} {
        allow get: if self(uid);
        allow create, update: if self(uid) && open(get(post(id)).data)
          && request.resource.data.keys().hasOnly(['uid', 'ids'])
          && request.resource.data.uid == uid && request.resource.data.ids is list
          && request.resource.data.ids.size() <= 1000;
        allow delete: if self(uid);
      }

      // A stamp on one of the neighbouring frames (m2, m1, p1, p2). Only the author of the post and the friends who
      // may see the frames can read or leave one; there is one stamp per person and frame, so the document id is
      // "<uid>_<frame>". Changing a stamp rewrites the document; nobody can edit anyone else's.
      match /frameReactions/{reactionID} {
        function owner() {
          return get(post(id)).data.author;
        }
        function friendship(a, b) {
          return exists(edge(a, b)) && get(edge(a, b)).data.status == 'friend';
        }
        function canSee() {
          return signedIn() && exists(post(id))
            && (self(owner()) || (friendship(request.auth.uid, owner()) && friendship(owner(), request.auth.uid)));
        }
        function validReaction() {
          let d = request.resource.data;
          return d.keys().hasOnly(['author', 'frame', 'stamp', 'created'])
            && d.author == request.auth.uid
            && d.frame in ['m2', 'm1', 'p1', 'p2']
            && d.stamp in ['eyes', 'laugh', 'really', 'fire', 'heart']
            && reactionID == request.auth.uid + '_' + d.frame
            && d.created == request.time;
        }
        allow read: if canSee();
        allow create: if canSee() && exists(profile(request.auth.uid)) && validReaction();
        allow update: if canSee() && resource.data.author == request.auth.uid && validReaction();
        allow delete: if signedIn() && (self(resource.data.author) || self(owner()));
      }

      match /comments/{commentID} {
        function comment(other) {
          return /databases/$(database)/documents/posts/$(id)/comments/$(other);
        }
        // A reply points at a top-level comment of the same post; replies do not nest.
        function validParent() {
          let d = request.resource.data;
          return !('parent' in d) || (uuid(d.parent) && d.parent != commentID
            && exists(comment(d.parent)) && !('parent' in get(comment(d.parent)).data));
        }
        function visible() {
          return open(get(post(id)).data);
        }
        allow read: if signedIn() && visible();
        // The author can close the conversation: what is there stays, nothing new comes.
        allow create: if signedIn() && uuid(commentID) && visible() && exists(profile(request.auth.uid))
          && !get(post(id)).data.get('closed', false)
          && request.resource.data.keys().hasOnly(['author', 'text', 'created', 'parent', 'gif'])
          && validGif(request.resource.data)
          && validParent()
          && self(request.resource.data.author) && request.resource.data.created == request.time
          && request.resource.data.text is string && request.resource.data.text.size() > 0
          && request.resource.data.text.size() <= 3000;
        allow delete: if signedIn() && (self(resource.data.author) || self(get(post(id)).data.author)
          || ('parent' in resource.data && self(get(comment(resource.data.parent)).data.author)));
        // A like on a comment: anyone signed in adds or takes back their own uid; nothing else can change.
        function like() {
          let old = resource.data.get('likedBy', []);
          let uid = request.auth.uid;
          return request.resource.data.diff(resource.data).affectedKeys().hasOnly(['likedBy'])
            && request.resource.data.likedBy is list
            && ((!(uid in old) && request.resource.data.likedBy == old.concat([uid]))
                || request.resource.data.likedBy == old.removeAll([uid]));
        }
        allow update: if signedIn() && visible() && like();
      }
    }

    // How often each tag has been used. Only the Cloud Functions write it; "name" repeats the document id so that a
    // prefix search can use a range query.
    match /tags/{tag} {
      allow read: if signedIn();
      allow write: if false;
    }

    // Private conversations. The thread id is the two member ids joined in sorted order.
    // Friends talk right away; anyone else starts a "request" the recipient must accept,
    // and the recipient's message setting decides whether a request may be sent at all.
    match /threads/{thread} {
      function isMember() {
        return signedIn() && request.auth.uid in resource.data.members;
      }
      function friends(a, b) {
        return exists(edge(a, b)) && get(edge(a, b)).data.status == 'friend';
      }
      function messagePolicy(uid) {
        return get(profile(uid)).data.get('messages', 'everyone');
      }
      function clear(other) {
        return !blocked(other, request.auth.uid) && !blocked(request.auth.uid, other);
      }
      function otherMember(members) {
        return members[0] == request.auth.uid ? members[1] : members[0];
      }
      function validNew() {
        let d = request.resource.data;
        let other = otherMember(d.members);
        return d.keys().hasOnly(['members', 'starter', 'status', 'last', 'lastFrom', 'updated', 'seen'])
          && d.members is list && d.members.size() == 2 && d.members[0] < d.members[1]
          && request.auth.uid in d.members
          && thread == d.members[0] + '_' + d.members[1]
          && d.starter == request.auth.uid && d.lastFrom == request.auth.uid
          && d.last is string && d.last.size() > 0 && d.last.size() <= 200
          && d.updated == request.time
          && d.seen.keys().hasOnly([request.auth.uid]) && d.seen[request.auth.uid] == request.time
          && exists(profile(other)) && messagePolicy(other) != 'nobody' && clear(other)
          && ((friends(request.auth.uid, other) && friends(other, request.auth.uid))
                ? d.status == 'open'
                : (d.status == 'request' && messagePolicy(other) == 'everyone'));
      }
      // Hiding or deleting a conversation is the person's own: a stamp under their own id in `hidden` or `cleared`,
      // or taking that stamp away again. The map of a field that is not there yet counts as empty.
      function ownEntry(field) {
        let d = request.resource.data;
        let o = resource.data;
        return !(field in d.diff(o).affectedKeys())
          || ((field in o ? d[field].diff(o[field]).affectedKeys() : d[field].keys().toSet()).hasOnly([request.auth.uid])
            && (!(request.auth.uid in d[field]) || d[field][request.auth.uid] == request.time));
      }
      function validChange() {
        let d = request.resource.data;
        let o = resource.data;
        let changed = d.diff(o).affectedKeys();
        return (changed.hasOnly(['last', 'lastFrom', 'updated'])
            && d.lastFrom == request.auth.uid && d.updated == request.time
            && d.last is string && d.last.size() > 0 && d.last.size() <= 200
            && messagePolicy(otherMember(o.members)) != 'nobody' && clear(otherMember(o.members))
            && (o.status == 'open' || (o.status == 'request' && o.starter == request.auth.uid)))
          || (changed.hasOnly(['status']) && o.status == 'request' && o.starter != request.auth.uid
            && d.status in ['open', 'declined'])
          || (changed.hasOnly(['hidden', 'cleared']) && ownEntry('hidden') && ownEntry('cleared'))
          || (changed.hasOnly(['seen'])
            && d.seen.diff(o.seen).affectedKeys().hasOnly([request.auth.uid])
            && d.seen[request.auth.uid] == request.time);
      }
      allow get, list: if isMember();
      allow create: if signedIn() && validNew();
      allow update: if isMember() && validChange();

      match /messages/{message} {
        function parent() {
          return /databases/$(database)/documents/threads/$(thread);
        }
        allow get, list: if signedIn() && request.auth.uid in get(parent()).data.members;
        allow create: if signedIn()
          && request.auth.uid in getAfter(parent()).data.members
          && request.resource.data.keys().hasOnly(['from', 'text', 'created', 'gif'])
          && validGif(request.resource.data)
          && request.resource.data.from == request.auth.uid
          && request.resource.data.text is string
          && request.resource.data.text.size() > 0 && request.resource.data.text.size() <= 2000
          && request.resource.data.created == request.time
          && messagePolicy(otherMember(getAfter(parent()).data.members)) != 'nobody'
          && clear(otherMember(getAfter(parent()).data.members))
          && (getAfter(parent()).data.status == 'open'
            || (getAfter(parent()).data.status == 'request'
              && getAfter(parent()).data.starter == request.auth.uid));
        allow delete: if signedIn() && resource.data.from == request.auth.uid;
      }
    }

    // Switches for the whole app, written by the admin page through its Cloud Function.
    match /config/{id} {
      allow get: if signedIn();
    }

    // Advertisements, written by the admin page through its Cloud Function (functions/ads.js). Whoever has seen or tapped
    // one leaves a single mark that nobody can read back; an advertiser is only told how many there are.
    match /ads/{id} {
      allow read: if signedIn() && resource.data.active == true;
      match /{mark}/{person} {
        allow create: if self(person) && mark in ['views', 'taps']
          && get(/databases/$(database)/documents/ads/$(id)).data.active == true
          && request.resource.data.keys().hasOnly(['at']) && request.resource.data.at == request.time;
      }
    }

    // At which second of a song its preview begins. Apple does not say, so whoever sets the words by ear helps the rest.
    match /songs/{id} {
      allow get: if signedIn();
      allow create, update: if signedIn() && id.matches('^[0-9]{1,20}$')
        && request.resource.data.keys().hasOnly(['shift', 'by', 'at']) && self(request.resource.data.by)
        && request.resource.data.shift is number && request.resource.data.shift >= 0 && request.resource.data.shift <= 3000
        && request.resource.data.at == request.time;
    }

    // A sound of somebody's own, for anybody's posts. The recording is in Storage, which takes it only after this
    // document exists. How many posts use it and whether it is hidden is written by the Cloud Functions.
    match /sounds/{id} {
      allow read: if signedIn();
      allow create: if signedIn() && uuid(id) && exists(profile(request.auth.uid))
        && request.resource.data.keys().hasOnly(['author', 'name', 'length', 'created', 'uses', 'hidden'])
        && self(request.resource.data.author)
        && request.resource.data.name is string && request.resource.data.name.size() > 0
        && request.resource.data.name.size() <= 40
        && request.resource.data.length is number && request.resource.data.length >= 1 && request.resource.data.length <= 15
        && request.resource.data.created == request.time
        && request.resource.data.uses == 0 && request.resource.data.hidden == false
        && getAfter(soundQuota(request.auth.uid)).data.last == id;
      allow update: if false;
      allow delete: if self(resource.data.author);
    }

    // Five sounds a day for one person. Every new one is counted in the same write, and each write counts exactly one.
    match /soundQuota/{uid} {
      function counts() {
        let d = request.resource.data;
        return d.keys().hasOnly(['last', 'since', 'count']) && uuid(d.last)
          && !exists(sound(d.last)) && existsAfter(sound(d.last))
          && ((d.count == 1 && d.since == request.time
              && (resource == null || resource.data.since < request.time - duration.value(1, 'd')))
            || (resource != null && d.since == resource.data.since && d.count == resource.data.count + 1 && d.count <= 5));
      }
      allow get: if self(uid);
      allow create, update: if self(uid) && counts();
    }

    // A report goes to the moderators and cannot be read back by anybody in the app.
    // A Drop: a picture or a film for 24 hours, for friends or for everybody. A list cannot be asked about the time, so
    // here only the circle counts; its picture and film close to the minute in the Storage rules, nobody is written
    // down as having seen it later, and the app of its author and the functions delete it.
    match /drops/{id} {
      function fresh(d) {
        return request.time < d.published + duration.value(24, 'h');
      }
      function drop() {
        return get(/databases/$(database)/documents/drops/$(id)).data;
      }
      allow read: if signedIn() && open(resource.data);
      allow create: if signedIn() && uuid(id) && self(request.resource.data.author)
        && request.resource.data.keys().hasOnly(['author', 'caption', 'published', 'revision', 'thumb', 'music', 'film', 'audience', 'place'])
        && (!('thumb' in request.resource.data) || request.resource.data.thumb is bool)
        && request.resource.data.caption is string && request.resource.data.caption.size() <= 5000
        && uuid(request.resource.data.revision) && request.resource.data.published == request.time
        && validMusic() && validFilm() && validPlace() && validAudience() && soundExists() && appleAllowed()
        && exists(profile(request.auth.uid));
      // Closing the account closes its Drops as well.
      allow update: if self(resource.data.author) && validAudience() && resource.data.audience != 'held'
        && request.resource.data.diff(resource.data).affectedKeys().hasOnly(['audience']);
      allow delete: if self(resource.data.author);

      // Who has seen it: everybody writes themselves down, only the author reads it.
      match /seen/{uid} {
        allow read: if signedIn() && self(drop().author);
        allow create: if self(uid) && !self(drop().author) && fresh(drop()) && open(drop())
          && request.resource.data.keys().hasOnly(['at']) && request.resource.data.at == request.time;
      }
    }

    match /reports/{id} {
      allow create: if signedIn()
        && request.resource.data.keys().hasOnly(['post', 'sound', 'author', 'reporter', 'reason', 'created'])
        && request.resource.data.reporter == request.auth.uid
        && ('sound' in request.resource.data
          ? !('post' in request.resource.data) && uuid(request.resource.data.sound)
          : request.resource.data.post is string && request.resource.data.post.size() <= 64)
        && request.resource.data.author is string && request.resource.data.author.size() <= 128
        && request.resource.data.reason in ['spam', 'inappropriate', 'harassment', 'rights', 'other']
        && request.resource.data.created == request.time;
      allow read, update, delete: if false;
    }

    // A support request goes to the support team (web back office) and cannot be read back in the app.
    match /support/{id} {
      allow create: if signedIn()
        && request.resource.data.keys().hasOnly(['uid', 'subject', 'message', 'status', 'created'])
        && request.resource.data.uid == request.auth.uid
        && request.resource.data.subject is string
        && request.resource.data.subject.size() >= 1 && request.resource.data.subject.size() <= 100
        && request.resource.data.message is string
        && request.resource.data.message.size() >= 1 && request.resource.data.message.size() <= 2000
        && request.resource.data.status == 'open'
        && request.resource.data.created == request.time;
      allow read, update, delete: if false;
    }

    // Unmatched paths have no grants (the "admins" collection is written only in the console).
  }
}
```

### Storage → Rules

```javascript
rules_version = '2';
service firebase.storage {
  match /b/{bucket}/o {
    match /media/{owner}/{id}/{file} {
      function author() {
        return request.auth != null && request.auth.uid == owner;
      }
      function sharedWithViewer() {
        let edge = firestore.get(/databases/(default)/documents/users/$(owner)/edges/$(request.auth.uid)).data;
        return edge.status == 'friend';
      }
      function published() {
        let post = firestore.get(/databases/(default)/documents/posts/$(id)).data;
        return post.author == owner && (post.get('audience', 'all') == 'all' || (post.audience != 'held' && sharedWithViewer())) && (
          file == 'public_' + post.revision + '.jpg' ||
          file == 'thumb_' + post.revision + '.jpg' ||
          file == 'film_' + post.revision + '.mp4' ||
          (file in ['live.mp4', 'frame0.jpg', 'frame1.jpg', 'frame3.jpg', 'frame4.jpg'] && sharedWithViewer())
        );
      }

      // Each request checks at most two Firestore documents. New posts have the moment around
      // the photo as a recording (live.mp4), older ones as frames; their unedited center (frame2) is private to the photographer, even after publication.
      allow get: if request.auth != null && (author() || published());
      allow create: if author()
        && id.matches('^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$')
        && ((request.resource.contentType == 'video/mp4' && (file == 'live.mp4'
          || file.matches('^film_[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}[.]mp4$')))
          || (request.resource.contentType == 'image/jpeg' && (file.matches('^frame[0-4][.]jpg$')
          || file.matches('^(public|thumb)_[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}[.]jpg$'))))
        && request.resource.size > 0 && request.resource.size <= (file.matches('^film_.*') ? 20 : 12) * 1024 * 1024;
      allow delete: if author();
    }

    // The photo with the code from somebody who asks for the badge. Nobody reads it but the back office, through its Cloud
    // Function, which deletes it with the decision.
    match /verify/{owner}/live.jpg {
      allow create, update: if request.auth != null && request.auth.uid == owner
        && request.resource.contentType == 'image/jpeg' && request.resource.size > 0 && request.resource.size <= 6 * 1024 * 1024;
      allow delete: if request.auth != null && request.auth.uid == owner;
    }

    // The files of a Drop close by themselves 24 hours after it was made.
    match /drops/{owner}/{id}/{file} {
      function author() {
        return request.auth != null && request.auth.uid == owner;
      }
      function friend() {
        return firestore.get(/databases/(default)/documents/users/$(owner)/edges/$(request.auth.uid)).data.status == 'friend';
      }
      function shown() {
        let drop = firestore.get(/databases/(default)/documents/drops/$(id)).data;
        return drop.author == owner && request.time < drop.published + duration.value(24, 'h')
          && (drop.audience == 'all' || (drop.audience != 'held' && friend()))
          && file in ['public_' + drop.revision + '.jpg', 'thumb_' + drop.revision + '.jpg', 'film_' + drop.revision + '.mp4'];
      }
      allow get: if request.auth != null && (author() || shown());
      allow create: if author()
        && id.matches('^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$')
        && ((request.resource.contentType == 'video/mp4'
          && file.matches('^film_[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}[.]mp4$'))
          || (request.resource.contentType == 'image/jpeg'
          && file.matches('^(public|thumb)_[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}[.]jpg$')))
        && request.resource.size > 0 && request.resource.size <= (file.matches('^film_.*') ? 20 : 12) * 1024 * 1024;
      allow delete: if author();
    }

    // A profile picture chosen from the gallery: any signed-in person may look at it, only its owner writes it.
    match /avatars/{owner}/{file} {
      allow get: if request.auth != null;
      allow create: if request.auth != null && request.auth.uid == owner
        && file.matches('^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}[.]jpg$')
        && request.resource.size > 0 && request.resource.size <= 3 * 1024 * 1024
        && request.resource.contentType == 'image/jpeg';
      allow delete: if request.auth != null && request.auth.uid == owner;
    }

    // The picture of an advertisement; only the server puts one here.
    match /ads/{file} {
      allow get: if request.auth != null;
    }

    // A sound somebody added. Its document in Firestore comes first, and there are five of those a day at most, so
    // nothing else can be stored here. A reported and hidden sound falls silent.
    match /sounds/{owner}/{file} {
      function entry() {
        return firestore.get(/databases/(default)/documents/sounds/$(file.split('[.]')[0])).data;
      }
      allow get: if request.auth != null && entry().author == owner && !entry().hidden;
      allow create: if request.auth != null && request.auth.uid == owner
        && file.matches('^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}[.]m4a$')
        && request.resource.size > 0 && request.resource.size <= 1024 * 1024
        && request.resource.contentType == 'audio/mp4' && resource == null && entry().author == owner;
    }
  }
}
```

## Konto testowe dla CI

Testy UI (workflow „iOS UI tests”, uruchamiany ręcznie w Actions) logują się na prawdziwe konto w Twoim projekcie Firebase. Użyj osobnego konta, nie własnego.

1. W aplikacji zarejestruj konto testowe (np. `rauls.ci@…`) z długim, losowym hasłem. Dodaj drugie konto testowe i opublikuj z niego co najmniej jedno zdjęcie.
2. W repozytorium dodaj sekrety **`UITEST_EMAIL`** i **`UITEST_PASSWORD`** (Settings → Secrets and variables → Actions).
3. Testy pomijają się same, gdy sekretów brak (np. w PR-ach z forków) albo gdy konto nie ma postów. Zrzuty ekranu z testów trafiają do artefaktu `feed-ios27` (7 dni), więc nie używaj prawdziwych danych osobowych.

## Automatyczne wdrażanie reguł (opcjonalne)

Zamiast wklejać reguły ręcznie, workflow `Firebase rules` może je wdrożyć po każdym pushu na `main`, po przejściu testów w emulatorze. Potrzebuje dwóch sekretów w GitHubie (Settings → Secrets and variables → Actions):

1. `FIREBASE_SERVICE_ACCOUNT`: cała zawartość pliku JSON z klucza konta usługi (Firebase Console → Ustawienia projektu → Konta usługi → Generuj nowy klucz prywatny). Konto potrzebuje roli Firebase Rules Admin.
2. `FIREBASE_PROJECT_ID`: identyfikator projektu z ustawień projektu.

Bez tych sekretów krok wdrożenia nic nie robi i zapisuje o tym wpis w podsumowaniu przebiegu. Po zapisaniu sekretu usuń pobrany plik JSON. Workflow uruchamia się przy zmianie plików reguł albo ręcznie (Actions → Firebase rules → Run workflow na gałęzi `main`).

## Powiadomienia i Cloud Functions

Katalog `functions/` zawiera funkcje, które tworzą powiadomienia (wiadomość, zaproszenie, komentarz, polubienie, „Trenduj”, utrata pierwszego miejsca) i wysyłają je push. Liczą też miejsca w trendach, znaczniki i użycia dźwięków, ukrywają dźwięki zgłoszone przez 3 osoby i usuwają konta.

Funkcje wymagają planu **Blaze** w projekcie Firebase. Przygotowanie jest jednorazowe:

1. W Google Cloud Console (IAM) nadaj kontu usługi z sekretu `FIREBASE_SERVICE_ACCOUNT` role: **Cloud Functions Admin**, **Service Account User** i **Artifact Registry Writer**.
2. Funkcje wdrażają się same po scaleniu zmian w `functions/` do `main`. Gdy wdrożenie się nie uda (brak planu Blaze lub ról), podsumowanie przebiegu to pokaże. Po poprawce uruchom ręcznie **Actions → Firebase functions → Run workflow**.
   Funkcja `deleteAccount` obsługuje przycisk „Usuń konto” w Ustawieniach, więc bez wdrożenia usuwanie konta nie zadziała.
3. Pierwsze wdrożenie może poprosić o włączenie interfejsów Cloud Build, Eventarc i Cloud Run. Włącz je w konsoli Google Cloud i uruchom workflow ponownie.

## Powiadomienia push (iOS)

Aplikacja rejestruje urządzenie po zalogowaniu i zapisuje token w `users/{uid}/devices/{token}`. Funkcje Cloud Functions wysyłają do niego wiadomość przy nowej wiadomości, zaproszeniu, komentarzu i polubieniu. Dotknięcie powiadomienia otwiera odpowiednie miejsce w aplikacji.

Jednorazowo trzeba połączyć Firebase z Apple. Nie wklejaj klucza do czatu ani do repozytorium.

1. Apple Developer → **Certificates, Identifiers & Profiles → Keys → +**. Nazwa dowolna, zaznacz **Apple Push Notifications service (APNs)**, utwórz i pobierz plik `.p8`. Zapisz też **Key ID** oraz **Team ID** (Membership).
2. Konsola Firebase → **Ustawienia projektu → Cloud Messaging → Konfiguracja aplikacji Apple** → aplikacja `pl.rauls` → **Klucz uwierzytelniania APNs → Prześlij**. Wskaż plik `.p8` i wpisz Key ID i Team ID.
3. Skrypt TestFlight sam włącza możliwość Push Notifications dla identyfikatora `pl.rauls` i tworzy profil, który ją zawiera. Jeśli używasz stałego profilu w sekrecie `DISTRIBUTION_PROFILE`, wygeneruj go ponownie po włączeniu Push i podmień sekret.
4. Po instalacji nowej wersji z TestFlight zaakceptuj prośbę o powiadomienia (albo włącz je w Ustawieniach aplikacji).

## Logowanie przez Apple

Ekran logowania ma przycisk „Kontynuuj z Apple”. Pierwsze logowanie tworzy konto Firebase bez hasła, a aplikacja prosi jeszcze o nazwę profilu i unikalny `@uchwyt`.

1. Konsola Firebase → **Authentication → Metoda logowania → Apple → Włącz → Zapisz**. Dla samej aplikacji iOS nie trzeba nic więcej wpisywać.
2. Klucz `.p8` z Apple Developer (Keys) może mieć jednocześnie **Apple Push Notifications service** i **Sign in with Apple** (główny identyfikator `pl.rauls`). Identyfikator klucza i Team ID przydadzą się później przy logowaniu przez Apple na Androidzie lub w sieci.
3. Skrypt TestFlight sam włącza możliwość Sign in with Apple dla `pl.rauls` i tworzy profil, który ją zawiera.

## Publikowanie w tle i Dynamic Island

- Po opublikowaniu zdjęcia aparat zamyka się od razu, a wysyłka trwa w tle. Postęp widać w pigułce na górze feedu, na ekranie blokady i w Dynamic Island (aktywność na żywo „Publikowanie”). Przy błędzie pojawia się „Ponów”.
- Rozszerzenie aplikacji ma osobny identyfikator `pl.rauls.live`. Skrypt TestFlight rejestruje go sam przy pierwszym buildzie i tworzy do niego tymczasowy profil. Nic nie trzeba robić w Apple Developer.
- Włączenie: iPhone → Ustawienia → Trendy → Aktywności na żywo.
- Do każdego nowego posta zapisywana jest też mała miniatura (`thumb_<rewizja>.jpg`). Siatki, profile i podgląd w feedzie pokazują ją od razu, a pełne zdjęcie doładowuje się w tle. Starsze posty miniatur nie mają i ładują się jak dotąd.
- Pobrane zdjęcia są też zapisywane na urządzeniu (pamięć podręczna), więc kolejne wejście nie pobiera ich ponownie. Wylogowanie czyści ten zapis.

## Zgłoszenia postów i dźwięków

Zgłoszenie zapisuje dokument w kolekcji `reports`: `post` albo `sound`, `author`, `reporter`, `reason` (`spam`, `inappropriate`, `harassment`, `rights` albo `other`) i `created`. Aplikacja może je tylko dodawać. Przeglądasz je w panelu `https://whostrendy.com/admin`, gdzie zgłoszony dźwięk można odsłuchać.

- **Post** znika od razu u zgłaszającego, a z aplikacji po usunięciu w panelu.
- **Dźwięk** zgłoszony przez 3 różne osoby ukrywa się sam. „Odrzuć zgłoszenie” go przywraca, a „Usuń dźwięk” kasuje razem z plikiem. Posty, które go używały, zostają bez niego.

## Nazwa aplikacji

Aplikacja nazywa się Trendy (nazwa pod ikoną, teksty w aplikacji i w Ustawieniach iPhone'a). Znak graficzny to litera T ze stopniem: prawe ramię stoi wyżej niż lewe. Ten sam znak oznacza znaczniki.

## Strona whostrendy.com i zaplecze (admin / wsparcie)

Folder `web/` to strona wizytówka (pobranie aplikacji, polityka prywatności, wsparcie) oraz panel `/admin`
ze zgłoszeniami postów i dźwięków, wiadomościami do wsparcia, wyszukiwarką osób, statystykami i wyłącznikiem muzyki Apple. Publikuje go
workflow **Firebase hosting** po scaleniu zmian w `web/` do `main`. Panel korzysta z funkcji `admin`
(`functions/admin.js`), którą wdraża workflow **Firebase functions**.

Jednorazowo, z telefonu:
1. **Rola konta usługi.** W Google Cloud Console → IAM dodaj kontu `firebase-adminsdk-…` rolę **Firebase Hosting Admin**
   (filtr: `Firebase Hosting`) oraz **Firebase Admin** (filtr: `firebase.admin`), jeśli workflow nie może utworzyć
   aplikacji internetowej. Potem uruchom ręcznie **Actions → Firebase hosting → Run workflow**.
2. **Aplikacja internetowa.** Jeśli panel pokazuje „Brak konfiguracji”, w konsoli Firebase dodaj aplikację
   internetową: Ustawienia projektu → Ogólne → Dodaj aplikację → Web. Hosting sam udostępni jej konfigurację.
3. **Konto administratora.** Panel loguje e-mailem i hasłem (nie przez Apple). Załóż takie konto w aplikacji
   albo w konsoli: Authentication → Użytkownicy → Dodaj użytkownika. Skopiuj jego **UID**.
4. **Uprawnienia.** W konsoli Firestore utwórz kolekcję `admins`, dokument o identyfikatorze równym tym UID
   i polu tekstowym `role` równym `admin` (pełny dostęp) albo `support` (zgłoszenia i wsparcie bez usuwania
   postów i blokowania kont). Reguły zabraniają zapisu do `admins` z aplikacji i z internetu.
5. **Domena whostrendy.com.** Firebase → Hosting → Dodaj domenę niestandardową → `whostrendy.com` i `www.whostrendy.com`
   (tę drugą jako przekierowanie na pierwszą).
   U rejestratora domeny dodaj rekordy DNS, które pokaże konsola (zwykle `A` i `TXT`), i poczekaj na certyfikat.
   Domena trafia automatycznie na listę autoryzowanych domen logowania.
6. **Linki.** W `web/config.js` ustaw `testflightUrl` (publiczny link TestFlight) i `supportEmail`, jeśli chcesz je
   pokazać na stronie. Zgłoszenia i wsparcie z aplikacji trafiają do kolekcji `reports` i `support`.


## Passkeys and the back office

- `functions/passkeys.js` (function `passkey`) makes and checks passkeys for the app and for `/admin`. It runs as
  `firebase-adminsdk-fbsvc@…`, which needs the role **Service Account Token Creator** (it has it by default). Without it
  no passkey can be added; `{"data":{"action":"ready"}}` posted to `/passkey` answers whether it works.
- `/admin` opens only with a passkey, used within the last 12 hours. The first sign-in with a password asks to add one.
- Lost every passkey of an administrator: delete the documents with their `uid` in the Firestore collection `passkeys`,
  then sign in with the password and add a new one.
- `adminLog` holds who changed what in the back office. None of these collections can be read from the app.

## Mail, sign-ins and the contact form

`functions/account.js` gives every account a sign (strokes and dots, one of them orange) that stands in all mail from us and in the app (Settings → Security), tells
people about sign-ins on new devices, sends links for a new password and takes the contact form of `whostrendy.com/support`.

Mail goes out through a Google Workspace mailbox. Until the two secrets are there, nothing is sent and the app uses the plain
messages of Firebase:

1. In the mailbox account turn on 2-step verification, then make an app password (Google account → Security → App passwords).
2. GitHub → Settings → Secrets and variables → Actions: `SMTP_USER` (the address) and `SMTP_PASSWORD` (the app password).
3. Run the workflow *Firebase functions* by hand.

## Trendy+ and the badge of a verified account

`functions/verify.js`. The subscription `pl.rauls.plus.month` (App Store Connect) gives Trendy+ at once; the app hands its signed
receipt to the server, which checks Apple's signature. With Trendy+ somebody can ask for the badge once the account is 30 days old, has
a picture, a description, five posts, a passkey, and nothing removed in 90 days. They give two places outside Trendy, one of
which carries the code from the app, and a photo taken on the spot with the code in hand (deleted with the decision). After a
refusal they can ask again in 30 days. Whoever works in the back office looks at it under *Weryfikacja*. Requests are taken
only after *Zacznij przyjmować*. A refusal leaves the rest of Trendy+ alone. The account of an administrator has the badge from
the moment its profile is made, and only it can take nicks such as `trendy` or `support`.
