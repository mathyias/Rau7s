// Site translations. The language is taken from the browser (navigator.languages); the switcher overrides it.
(function () {
  const T = {
    pl: {
      'nav.support': 'Wsparcie', 'nav.privacy': 'Prywatność',
      'hero.title': 'Zdjęcie to nie jeden moment.',
      'hero.text': 'Aparat RAULS zachowuje surowe klatki tuż przed i tuż po migawce. Znajomi widzą całą chwilę, reszta świata widzi tylko zdjęcie główne.',
      'cta.appstore': 'Pobierz w App Store', 'cta.testflight': 'Dołącz do testów',
      'how.title': 'Jak to działa',
      's1.title': 'Aparat, który pamięta', 's1.text': 'Zanim naciśniesz migawkę, aparat już zapisuje klatki. Zostają dwie przed i dwie po zdjęciu, surowe, bez filtrów i bez wybierania najlepszych.',
      's2.title': 'Feed w poziomie', 's2.text': 'Przesuwasz zdjęcia na boki, jak karty. Serce, komentarze, zapisywanie i udostępnianie. Bez ocen i bez dopasowywania ludzi.',
      's3.title': 'Klatki RAULS dla znajomych', 's3.text': 'Na profilu znajomego otwierasz całą chwilę: od −2 do +2. Nikt nie wybiera najlepszej klatki, więc widzisz, jak było naprawdę.',
      's4.title': 'Komentarze i oznaczenia', 's4.text': 'Odpowiedzi w wątkach, oznaczanie znajomych przez @ i powiadomienia, gdy ktoś Cię wspomni.',
      's5.title': 'Prywatność z zasadą', 's5.text': 'Nieznajomi widzą tylko zdjęcie główne. Klatki odblokowuje wzajemna akceptacja zaproszenia, a usunięcie znajomego od razu je zabiera.',
      'f1.title': 'Tylko z aparatu', 'f1.text': 'Brak zdjęć z galerii. Każde zdjęcie ma swoje klatki sprzed i po.',
      'f2.title': 'Wiadomości', 'f2.text': 'Rozmowy ze znajomymi, a od obcych prośby, które sam akceptujesz.',
      'f3.title': 'Publikacja w tle', 'f3.text': 'Wysyłka trwa dalej po zamknięciu aparatu, z postępem na ekranie blokady.',
      'f4.title': 'Jasny i ciemny', 'f4.text': 'Wygląd i język dopasowują się do ustawień Twojego iPhone\'a.',
      'cta.title': 'Zobacz całą chwilę.', 'cta.text': 'RAULS na iPhone\'a.',
      'foot.support': 'Wsparcie', 'foot.privacy': 'Polityka prywatności',
      'mock.foryou': 'Dla Ciebie', 'mock.friends': 'Znajomi', 'mock.main': 'Główne', 'mock.caption': 'Droga wzdłuż wybrzeża, złota godzina.',
      'mock.locked': 'Klatki tylko dla znajomych', 'mock.stranger': 'Nieznajomy', 'mock.friend': 'Znajomy',
      'mock.comments': 'Komentarze', 'mock.c1': 'Ale kadr! Gdzie to było?', 'mock.c2': '@ola Wielki Sur, rano.', 'mock.reply': 'Odpowiedz', 'mock.add': 'Dodaj komentarz…',
      'mock.buffer': 'Bufor klatek',
      'support.title': 'Wsparcie',
      'support.intro': 'Potrzebujesz pomocy z kontem, zdjęciami albo powiadomieniami? Najszybciej napiszesz do nas z aplikacji.',
      'support.h1': 'Z aplikacji', 'support.p1': 'Profil → zębatka → Centrum pomocy → Napisz do wsparcia. Odpowiemy e-mailem na adres przypisany do Twojego konta.',
      'support.h2': 'Zgłaszanie treści', 'support.p2': 'Stuknij „…” przy poście i wybierz „Zgłoś post”. Zgłoszenia sprawdza zespół, a posty łamiące zasady usuwamy.',
      'support.h3': 'Usuwanie konta', 'support.p3': 'Profil → zębatka → Konto → Usuń konto. Zdjęcia, klatki, komentarze, znajomi i wiadomości zostaną skasowane.',
      'support.mail': 'E-mail',
    },
    en: {
      'nav.support': 'Support', 'nav.privacy': 'Privacy',
      'hero.title': 'A photo is not a single moment.',
      'hero.text': 'The RAULS camera keeps the raw frames just before and just after the shutter. Friends see the whole moment, everyone else sees only the main photo.',
      'cta.appstore': 'Download on the App Store', 'cta.testflight': 'Join the beta',
      'how.title': 'How it works',
      's1.title': 'A camera that remembers', 's1.text': 'Before you press the shutter the camera is already saving frames. Two before and two after the photo stay, raw, with no filters and no picking the best one.',
      's2.title': 'A horizontal feed', 's2.text': 'Swipe photos sideways like cards. Hearts, comments, saving and sharing. No ratings and no matching people.',
      's3.title': 'RAULS frames for friends', 's3.text': 'On a friend\'s profile you open the whole moment: from −2 to +2. Nobody picks the best frame, so you see how it really was.',
      's4.title': 'Comments and mentions', 's4.text': 'Threaded replies, tagging friends with @ and a notification when someone mentions you.',
      's5.title': 'Privacy with a rule', 's5.text': 'Strangers only see the main photo. Frames unlock when an invitation is accepted by both, and removing a friend takes them away at once.',
      'f1.title': 'Camera only', 'f1.text': 'No gallery imports. Every photo has its own frames from before and after.',
      'f2.title': 'Messages', 'f2.text': 'Chat with friends; messages from strangers arrive as requests you accept.',
      'f3.title': 'Publishing in the background', 'f3.text': 'Uploading continues after the camera closes, with progress on the Lock Screen.',
      'f4.title': 'Light and dark', 'f4.text': 'Appearance and language follow your iPhone settings.',
      'cta.title': 'See the whole moment.', 'cta.text': 'RAULS for iPhone.',
      'foot.support': 'Support', 'foot.privacy': 'Privacy policy',
      'mock.foryou': 'For you', 'mock.friends': 'Friends', 'mock.main': 'Main', 'mock.caption': 'Coast road, golden hour.',
      'mock.locked': 'Frames for friends only', 'mock.stranger': 'Stranger', 'mock.friend': 'Friend',
      'mock.comments': 'Comments', 'mock.c1': 'What a shot! Where was this?', 'mock.c2': '@ola Big Sur, this morning.', 'mock.reply': 'Reply', 'mock.add': 'Add a comment…',
      'mock.buffer': 'Frame buffer',
      'support.title': 'Support',
      'support.intro': 'Need help with your account, photos or notifications? The fastest way is to write to us from the app.',
      'support.h1': 'From the app', 'support.p1': 'Profile → gear → Help Center → Write to support. We reply by e-mail to the address on your account.',
      'support.h2': 'Reporting content', 'support.p2': 'Tap "…" on a post and choose "Report post". The team reviews reports and removes posts that break the rules.',
      'support.h3': 'Deleting your account', 'support.p3': 'Profile → gear → Account → Delete account. Photos, frames, comments, friends and messages are erased.',
      'support.mail': 'E-mail',
    },
    fr: {
      'nav.support': 'Assistance', 'nav.privacy': 'Confidentialité',
      'hero.title': 'Une photo n\'est pas un seul instant.',
      'hero.text': 'L\'appareil RAULS garde les images brutes juste avant et juste après le déclenchement. Vos amis voient tout l\'instant, les autres ne voient que la photo principale.',
      'cta.appstore': 'Télécharger sur l\'App Store', 'cta.testflight': 'Rejoindre la bêta',
      'how.title': 'Comment ça marche',
      's1.title': 'Un appareil qui se souvient', 's1.text': 'Avant même d\'appuyer sur le déclencheur, l\'appareil enregistre des images. Deux avant et deux après la photo sont conservées, brutes, sans filtre et sans choisir la meilleure.',
      's2.title': 'Un fil horizontal', 's2.text': 'Faites glisser les photos sur le côté comme des cartes. Cœurs, commentaires, enregistrement et partage. Sans notes ni rencontres.',
      's3.title': 'Images RAULS pour les amis', 's3.text': 'Sur le profil d\'un ami, vous ouvrez tout l\'instant : de −2 à +2. Personne ne choisit la meilleure image, vous voyez comment c\'était vraiment.',
      's4.title': 'Commentaires et mentions', 's4.text': 'Réponses en fil, identification des amis avec @ et notification quand on vous mentionne.',
      's5.title': 'Une confidentialité avec une règle', 's5.text': 'Les inconnus ne voient que la photo principale. Les images se débloquent quand l\'invitation est acceptée des deux côtés, et retirer un ami les enlève aussitôt.',
      'f1.title': 'Appareil uniquement', 'f1.text': 'Pas d\'import depuis la galerie. Chaque photo a ses images d\'avant et d\'après.',
      'f2.title': 'Messages', 'f2.text': 'Discutez avec vos amis ; les messages d\'inconnus arrivent comme des demandes que vous acceptez.',
      'f3.title': 'Publication en arrière-plan', 'f3.text': 'L\'envoi continue après la fermeture de l\'appareil, avec la progression sur l\'écran verrouillé.',
      'f4.title': 'Clair et sombre', 'f4.text': 'L\'apparence et la langue suivent les réglages de votre iPhone.',
      'cta.title': 'Voyez tout l\'instant.', 'cta.text': 'RAULS pour iPhone.',
      'foot.support': 'Assistance', 'foot.privacy': 'Politique de confidentialité',
      'mock.foryou': 'Pour vous', 'mock.friends': 'Amis', 'mock.main': 'Principale', 'mock.caption': 'Route côtière, heure dorée.',
      'mock.locked': 'Images réservées aux amis', 'mock.stranger': 'Inconnu', 'mock.friend': 'Ami',
      'mock.comments': 'Commentaires', 'mock.c1': 'Quel cadrage ! C\'était où ?', 'mock.c2': '@ola Big Sur, ce matin.', 'mock.reply': 'Répondre', 'mock.add': 'Ajouter un commentaire…',
      'mock.buffer': 'Tampon d\'images',
      'support.title': 'Assistance',
      'support.intro': 'Besoin d\'aide pour votre compte, vos photos ou les notifications ? Le plus rapide est de nous écrire depuis l\'application.',
      'support.h1': 'Depuis l\'application', 'support.p1': 'Profil → engrenage → Centre d\'aide → Écrire à l\'assistance. Nous répondons par e-mail à l\'adresse de votre compte.',
      'support.h2': 'Signaler un contenu', 'support.p2': 'Touchez « … » sur une publication et choisissez « Signaler ». L\'équipe examine les signalements et supprime les publications contraires aux règles.',
      'support.h3': 'Supprimer votre compte', 'support.p3': 'Profil → engrenage → Compte → Supprimer le compte. Photos, images, commentaires, amis et messages sont effacés.',
      'support.mail': 'E-mail',
    },
    de: {
      'nav.support': 'Support', 'nav.privacy': 'Datenschutz',
      'hero.title': 'Ein Foto ist nicht nur ein Moment.',
      'hero.text': 'Die RAULS-Kamera behält die unbearbeiteten Bilder kurz vor und kurz nach dem Auslösen. Freunde sehen den ganzen Moment, alle anderen nur das Hauptfoto.',
      'cta.appstore': 'Laden im App Store', 'cta.testflight': 'Beta beitreten',
      'how.title': 'So funktioniert es',
      's1.title': 'Eine Kamera, die sich erinnert', 's1.text': 'Schon bevor du auslöst, speichert die Kamera Bilder. Zwei vor und zwei nach dem Foto bleiben erhalten, unbearbeitet, ohne Filter und ohne Auswahl des besten Bildes.',
      's2.title': 'Ein horizontaler Feed', 's2.text': 'Wische Fotos wie Karten zur Seite. Herzen, Kommentare, Speichern und Teilen. Ohne Bewertungen und ohne Matching.',
      's3.title': 'RAULS-Bilder für Freunde', 's3.text': 'Auf dem Profil eines Freundes öffnest du den ganzen Moment: von −2 bis +2. Niemand wählt das beste Bild, du siehst, wie es wirklich war.',
      's4.title': 'Kommentare und Erwähnungen', 's4.text': 'Antworten in Threads, Freunde mit @ markieren und eine Mitteilung, wenn dich jemand erwähnt.',
      's5.title': 'Datenschutz mit Regel', 's5.text': 'Fremde sehen nur das Hauptfoto. Die Bilder werden freigeschaltet, wenn beide die Einladung akzeptiert haben, und wer einen Freund entfernt, nimmt ihm sofort den Zugriff.',
      'f1.title': 'Nur aus der Kamera', 'f1.text': 'Kein Import aus der Galerie. Jedes Foto hat seine eigenen Bilder davor und danach.',
      'f2.title': 'Nachrichten', 'f2.text': 'Chatte mit Freunden; Nachrichten von Fremden kommen als Anfragen, die du annimmst.',
      'f3.title': 'Veröffentlichen im Hintergrund', 'f3.text': 'Der Upload läuft nach dem Schließen der Kamera weiter, mit Fortschritt auf dem Sperrbildschirm.',
      'f4.title': 'Hell und dunkel', 'f4.text': 'Darstellung und Sprache folgen den Einstellungen deines iPhones.',
      'cta.title': 'Sieh den ganzen Moment.', 'cta.text': 'RAULS für iPhone.',
      'foot.support': 'Support', 'foot.privacy': 'Datenschutzerklärung',
      'mock.foryou': 'Für dich', 'mock.friends': 'Freunde', 'mock.main': 'Haupt', 'mock.caption': 'Küstenstraße, goldene Stunde.',
      'mock.locked': 'Bilder nur für Freunde', 'mock.stranger': 'Fremde Person', 'mock.friend': 'Freund',
      'mock.comments': 'Kommentare', 'mock.c1': 'Was für ein Bild! Wo war das?', 'mock.c2': '@ola Big Sur, heute Morgen.', 'mock.reply': 'Antworten', 'mock.add': 'Kommentar hinzufügen…',
      'mock.buffer': 'Bildpuffer',
      'support.title': 'Support',
      'support.intro': 'Brauchst du Hilfe mit Konto, Fotos oder Mitteilungen? Am schnellsten schreibst du uns direkt in der App.',
      'support.h1': 'In der App', 'support.p1': 'Profil → Zahnrad → Hilfecenter → An den Support schreiben. Wir antworten per E-Mail an die Adresse deines Kontos.',
      'support.h2': 'Inhalte melden', 'support.p2': 'Tippe bei einem Beitrag auf „…“ und wähle „Beitrag melden“. Das Team prüft Meldungen und entfernt Beiträge, die gegen die Regeln verstoßen.',
      'support.h3': 'Konto löschen', 'support.p3': 'Profil → Zahnrad → Konto → Konto löschen. Fotos, Bilder, Kommentare, Freunde und Nachrichten werden gelöscht.',
      'support.mail': 'E-Mail',
    },
    es: {
      'nav.support': 'Soporte', 'nav.privacy': 'Privacidad',
      'hero.title': 'Una foto no es un solo momento.',
      'hero.text': 'La cámara RAULS guarda los fotogramas sin editar justo antes y justo después del disparo. Tus amigos ven todo el momento y los demás solo la foto principal.',
      'cta.appstore': 'Descargar en App Store', 'cta.testflight': 'Unirse a la beta',
      'how.title': 'Cómo funciona',
      's1.title': 'Una cámara que recuerda', 's1.text': 'Antes de pulsar el disparador, la cámara ya guarda fotogramas. Se conservan dos antes y dos después, sin editar, sin filtros y sin elegir el mejor.',
      's2.title': 'Un feed horizontal', 's2.text': 'Desliza las fotos hacia los lados como tarjetas. Corazones, comentarios, guardar y compartir. Sin valoraciones ni emparejamientos.',
      's3.title': 'Fotogramas RAULS para amigos', 's3.text': 'En el perfil de un amigo abres todo el momento: de −2 a +2. Nadie elige el mejor fotograma, así ves cómo fue de verdad.',
      's4.title': 'Comentarios y menciones', 's4.text': 'Respuestas en hilos, etiquetas a amigos con @ y un aviso cuando alguien te menciona.',
      's5.title': 'Privacidad con una regla', 's5.text': 'Los desconocidos solo ven la foto principal. Los fotogramas se desbloquean cuando ambos aceptan la invitación, y quitar a un amigo se los retira al instante.',
      'f1.title': 'Solo desde la cámara', 'f1.text': 'Sin importar de la galería. Cada foto tiene sus fotogramas de antes y después.',
      'f2.title': 'Mensajes', 'f2.text': 'Chatea con amigos; los mensajes de desconocidos llegan como solicitudes que aceptas.',
      'f3.title': 'Publicar en segundo plano', 'f3.text': 'La subida continúa al cerrar la cámara, con el progreso en la pantalla de bloqueo.',
      'f4.title': 'Claro y oscuro', 'f4.text': 'El aspecto y el idioma siguen los ajustes de tu iPhone.',
      'cta.title': 'Ve todo el momento.', 'cta.text': 'RAULS para iPhone.',
      'foot.support': 'Soporte', 'foot.privacy': 'Política de privacidad',
      'mock.foryou': 'Para ti', 'mock.friends': 'Amigos', 'mock.main': 'Principal', 'mock.caption': 'Carretera costera, hora dorada.',
      'mock.locked': 'Fotogramas solo para amigos', 'mock.stranger': 'Desconocido', 'mock.friend': 'Amigo',
      'mock.comments': 'Comentarios', 'mock.c1': '¡Qué encuadre! ¿Dónde fue?', 'mock.c2': '@ola Big Sur, esta mañana.', 'mock.reply': 'Responder', 'mock.add': 'Añade un comentario…',
      'mock.buffer': 'Búfer de fotogramas',
      'support.title': 'Soporte',
      'support.intro': '¿Necesitas ayuda con tu cuenta, tus fotos o las notificaciones? Lo más rápido es escribirnos desde la app.',
      'support.h1': 'Desde la app', 'support.p1': 'Perfil → engranaje → Centro de ayuda → Escribir a soporte. Respondemos por correo a la dirección de tu cuenta.',
      'support.h2': 'Denunciar contenido', 'support.p2': 'Toca «…» en una publicación y elige «Denunciar». El equipo revisa las denuncias y elimina las publicaciones que incumplen las normas.',
      'support.h3': 'Eliminar la cuenta', 'support.p3': 'Perfil → engranaje → Cuenta → Eliminar cuenta. Se borran fotos, fotogramas, comentarios, amigos y mensajes.',
      'support.mail': 'Correo',
    },
    it: {
      'nav.support': 'Assistenza', 'nav.privacy': 'Privacy',
      'hero.title': 'Una foto non è un solo momento.',
      'hero.text': 'La fotocamera RAULS conserva i fotogrammi originali subito prima e subito dopo lo scatto. Gli amici vedono tutto il momento, gli altri solo la foto principale.',
      'cta.appstore': 'Scarica su App Store', 'cta.testflight': 'Unisciti alla beta',
      'how.title': 'Come funziona',
      's1.title': 'Una fotocamera che ricorda', 's1.text': 'Prima ancora di premere lo scatto, la fotocamera salva fotogrammi. Ne restano due prima e due dopo la foto, originali, senza filtri e senza scegliere il migliore.',
      's2.title': 'Un feed orizzontale', 's2.text': 'Scorri le foto di lato come carte. Cuori, commenti, salvataggio e condivisione. Senza voti e senza abbinamenti.',
      's3.title': 'Fotogrammi RAULS per gli amici', 's3.text': 'Sul profilo di un amico apri tutto il momento: da −2 a +2. Nessuno sceglie il fotogramma migliore, così vedi com\'è andata davvero.',
      's4.title': 'Commenti e menzioni', 's4.text': 'Risposte nei thread, amici taggati con @ e una notifica quando qualcuno ti menziona.',
      's5.title': 'Privacy con una regola', 's5.text': 'Gli sconosciuti vedono solo la foto principale. I fotogrammi si sbloccano quando l\'invito è accettato da entrambi, e rimuovere un amico li toglie subito.',
      'f1.title': 'Solo dalla fotocamera', 'f1.text': 'Nessuna importazione dalla galleria. Ogni foto ha i suoi fotogrammi di prima e dopo.',
      'f2.title': 'Messaggi', 'f2.text': 'Scrivi agli amici; i messaggi degli sconosciuti arrivano come richieste che accetti tu.',
      'f3.title': 'Pubblicazione in background', 'f3.text': 'Il caricamento continua dopo la chiusura della fotocamera, con l\'avanzamento sulla schermata di blocco.',
      'f4.title': 'Chiaro e scuro', 'f4.text': 'Aspetto e lingua seguono le impostazioni del tuo iPhone.',
      'cta.title': 'Guarda tutto il momento.', 'cta.text': 'RAULS per iPhone.',
      'foot.support': 'Assistenza', 'foot.privacy': 'Informativa sulla privacy',
      'mock.foryou': 'Per te', 'mock.friends': 'Amici', 'mock.main': 'Principale', 'mock.caption': 'Strada costiera, ora d\'oro.',
      'mock.locked': 'Fotogrammi solo per gli amici', 'mock.stranger': 'Sconosciuto', 'mock.friend': 'Amico',
      'mock.comments': 'Commenti', 'mock.c1': 'Che scatto! Dov\'era?', 'mock.c2': '@ola Big Sur, stamattina.', 'mock.reply': 'Rispondi', 'mock.add': 'Aggiungi un commento…',
      'mock.buffer': 'Buffer dei fotogrammi',
      'support.title': 'Assistenza',
      'support.intro': 'Ti serve aiuto con l\'account, le foto o le notifiche? Il modo più rapido è scriverci dall\'app.',
      'support.h1': 'Dall\'app', 'support.p1': 'Profilo → ingranaggio → Centro assistenza → Scrivi all\'assistenza. Rispondiamo via e-mail all\'indirizzo del tuo account.',
      'support.h2': 'Segnalare contenuti', 'support.p2': 'Tocca «…» su un post e scegli «Segnala». Il team esamina le segnalazioni e rimuove i post che violano le regole.',
      'support.h3': 'Eliminare l\'account', 'support.p3': 'Profilo → ingranaggio → Account → Elimina account. Foto, fotogrammi, commenti, amici e messaggi vengono cancellati.',
      'support.mail': 'E-mail',
    },
  };
  const NAMES = { pl: 'Polski', en: 'English', fr: 'Français', de: 'Deutsch', es: 'Español', it: 'Italiano' };

  function pick() {
    const saved = localStorage.getItem('rauls-lang');
    if (saved && T[saved]) return saved;
    for (const tag of navigator.languages || [navigator.language || 'en']) {
      const code = String(tag).slice(0, 2).toLowerCase();
      if (T[code]) return code;
    }
    return 'en';
  }

  function apply(lang) {
    document.documentElement.lang = lang;
    for (const node of document.querySelectorAll('[data-i18n]')) {
      const value = T[lang][node.dataset.i18n] ?? T.en[node.dataset.i18n];
      if (value != null) node.textContent = value;
    }
    const select = document.getElementById('lang');
    if (select) select.value = lang;
    document.dispatchEvent(new CustomEvent('rauls-lang', { detail: lang }));
  }

  window.RAULS_I18N = { T, apply };
  document.addEventListener('DOMContentLoaded', () => {
    const select = document.getElementById('lang');
    if (select) {
      for (const [code, name] of Object.entries(NAMES)) select.add(new Option(name, code));
      select.addEventListener('change', () => { localStorage.setItem('rauls-lang', select.value); apply(select.value); });
    }
    apply(pick());
  });
})();
