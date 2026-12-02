// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get appTitle => 'repetita';

  @override
  String get close => 'Chiudi';

  @override
  String get cancel => 'Annulla';

  @override
  String get save => 'Salva';

  @override
  String get delete => 'Elimina';

  @override
  String get edit => 'Modifica';

  @override
  String get ok => 'OK';

  @override
  String get search => 'Cerca';

  @override
  String get navHome => 'Mazzi';

  @override
  String get navStats => 'Statistiche';

  @override
  String get navSettings => 'Impostazioni';

  @override
  String get noDecksYet => 'Nessun mazzo presente. Tocca + per crearne uno.';

  @override
  String get createFirstDeckPrompt =>
      'Crea il tuo primo mazzo per iniziare a studiare con la ripetizione spaziata.';

  @override
  String get createDeck => 'Crea mazzo';

  @override
  String get newDeck => 'Nuovo mazzo';

  @override
  String get deckName => 'Nome mazzo';

  @override
  String get deckDescription => 'Descrizione (opzionale)';

  @override
  String get cards => 'Carte';

  @override
  String get stats => 'Statistiche';

  @override
  String get backup => 'Backup e ripristino';

  @override
  String get settings => 'Impostazioni';

  @override
  String dueCount(int count) {
    return '$count da ripassare';
  }

  @override
  String get addCard => 'Aggiungi carta';

  @override
  String get editCard => 'Modifica carta';

  @override
  String get cardFront => 'Fronte (Domanda / Prompt)';

  @override
  String get cardBack => 'Retro (Risposta / Spiegazione)';

  @override
  String get deleteCardConfirmation =>
      'Sei sicuro di voler eliminare questa carta?';

  @override
  String get studySessionTitle => 'Sessione di studio';

  @override
  String get showAnswer => 'Mostra risposta';

  @override
  String get ratingAgain => 'Ripeti';

  @override
  String get ratingHard => 'Difficile';

  @override
  String get ratingGood => 'Buono';

  @override
  String get ratingEasy => 'Facile';

  @override
  String get retentionRate => 'Tasso di ritenzione';

  @override
  String get totalReviews => 'Revisioni totali';

  @override
  String get stateNew => 'Nuova';

  @override
  String get stateLearning => 'Apprendimento';

  @override
  String get stateReview => 'Ripasso';

  @override
  String get stateRelearning => 'Riapprendimento';

  @override
  String get backupTitle => 'Backup e trasferimento';

  @override
  String get exportBackup => 'Esporta backup JSON';

  @override
  String get exportDescription =>
      'Crea un backup JSON offline di tutti i tuoi mazzi, carte e cronologia.';

  @override
  String get settingsTitle => 'Impostazioni';

  @override
  String appSubtitle(String version) {
    return 'Motore a ripetizione spaziata offline • $version';
  }

  @override
  String get settingsAppearanceTitle => 'Aspetto e Schermo';

  @override
  String get settingsAppearanceDesc => 'Tema, schermo, movimento';

  @override
  String get settingsStudyAlgorithmTitle => 'Studio e Ripasso';

  @override
  String get settingsStudyAlgorithmDesc => 'FSRS, ritenzione, promemoria';

  @override
  String get settingsLanguageDesc => 'Lingua interfaccia';

  @override
  String get settingsBackupDesc => 'Backup JSON e CSV';

  @override
  String get settingsUpdatesTitle => 'Aggiornamenti';

  @override
  String get settingsUpdatesDesc => 'Verifica release GitHub';

  @override
  String get settingsAboutTitle => 'Info e Crediti';

  @override
  String get settingsAboutDesc => 'Licenza MIT e crediti';

  @override
  String get sectionAppearance => 'Aspetto';

  @override
  String get themeMode => 'Tema';

  @override
  String get themeModeSubtitle => 'Chiaro, Scuro o AMOLED';

  @override
  String get themeSystem => 'Predefinito di sistema';

  @override
  String get themeDark => 'Tema Scuro';

  @override
  String get themeAmoled => 'AMOLED (Nero assoluto)';

  @override
  String get themeLight => 'Tema Chiaro';

  @override
  String get themeAmoledSubtitle => 'Nero puro per display OLED';

  @override
  String get refreshRate => 'Frequenza di aggiornamento';

  @override
  String get refreshRateAuto => 'Predefinito di sistema (Dinamico)';

  @override
  String get refreshRateAutoDesc =>
      'Frequenza adattiva gestita dal sistema operativo Android';

  @override
  String get refreshRatePowerSave => 'Risparmio batteria (60 Hz)';

  @override
  String get refreshRatePowerSaveDesc =>
      'Blocca a 60 Hz per minimizzare il consumo della GPU';

  @override
  String get refreshRateHigh => 'Massima fluidità (90/120 Hz)';

  @override
  String get refreshRateHighDesc =>
      'Massima frequenza supportata per transizioni ultra-fluide';

  @override
  String get animationIntensity => 'Intensità animazioni';

  @override
  String get animationIntensitySubtitle => 'Transizioni e animazioni';

  @override
  String get animationReduced => 'Ridotte';

  @override
  String get animationReducedDesc => 'Istantanee, risparmio batteria';

  @override
  String get animationStandard => 'Standard';

  @override
  String get animationStandardDesc => 'Fluide e bilanciate';

  @override
  String get animationExpressive => 'Espressive';

  @override
  String get animationExpressiveDesc => 'Fisica elastica dinamica';

  @override
  String get testMotion => 'Prova movimento';

  @override
  String get hapticFeedback => 'Feedback aptico';

  @override
  String get hapticFeedbackSubtitle => 'Vibrazione al tocco';

  @override
  String get hapticOff => 'Disattivato';

  @override
  String get hapticOffDesc => 'Nessuna vibrazione';

  @override
  String get hapticLight => 'Leggero';

  @override
  String get hapticLightDesc => 'Click leggeri';

  @override
  String get hapticMedium => 'Medio';

  @override
  String get hapticMediumDesc => 'Impulso bilanciato';

  @override
  String get hapticStrong => 'Forte';

  @override
  String get hapticStrongDesc => 'Feedback deciso';

  @override
  String get testHaptic => 'Prova vibrazione';

  @override
  String get sectionLanguage => 'Lingua e localizzazione';

  @override
  String get language => 'Lingua';

  @override
  String get systemLanguageSubtitle => 'Segui la lingua del dispositivo';

  @override
  String get english => 'English';

  @override
  String get italian => 'Italiano';

  @override
  String get spanish => 'Español';

  @override
  String get comingSoon => 'Prossimamente';

  @override
  String get active => 'Attiva';

  @override
  String get sectionStudyAlgorithm => 'Studio e ripasso';

  @override
  String get fsrsParameters => 'Parametri algoritmo FSRS';

  @override
  String retentionTarget(int percent) {
    return 'Target memorizzazione: $percent%';
  }

  @override
  String get desiredRetention => 'Ritenzione desiderata';

  @override
  String get desiredRetentionDesc =>
      'Probabilità di ricordo stimata al ripasso. Una ritenzione più alta richiede ripassi più frequenti.';

  @override
  String get maxInterval => 'Intervallo massimo';

  @override
  String get maxIntervalDesc =>
      'Intervallo massimo di ripasso espresso in giorni.';

  @override
  String get resetFsrsDefaults => 'Ripristina predefiniti';

  @override
  String get fsrsWeights => 'Pesi del modello FSRS';

  @override
  String get studyReminders => 'Promemoria di studio';

  @override
  String get studyRemindersSubtitle => 'Avvisi giornalieri';

  @override
  String get remindersOff => 'Disattivate';

  @override
  String get enableReminders => 'Promemoria giornaliero di studio';

  @override
  String get reminderTime => 'Orario promemoria';

  @override
  String get testNotification => 'Invia notifica di prova';

  @override
  String get notificationTitle => 'È ora di ripassare con repetita!';

  @override
  String get notificationBody =>
      'Hai delle flashcard in scadenza da ripassare oggi.';

  @override
  String get notificationSent => 'Notifica di prova inviata!';

  @override
  String get reminderDesc =>
      'Ricevi un promemoria ogni giorno all\'orario stabilito per mantenere costante la tua memoria.';

  @override
  String get desktopNotifications => 'Notifiche desktop';

  @override
  String get desktopNotificationsActive => 'Notifiche di sistema attive';

  @override
  String get desktopNotificationsDisabled => 'Notifiche di sistema disattivate';

  @override
  String get desktopNotificationsExplanation =>
      'Su Windows e macOS, le notifiche sono attive durante l\'esecuzione dell\'applicazione. I promemoria giornalieri ad orario fisso non possono attivarsi se il programma è chiuso.';

  @override
  String get loadSampleDeck => 'Carica mazzo di esempio';

  @override
  String get sampleDeckLoaded => 'Mazzo di esempio caricato con successo!';

  @override
  String get sectionDataBackup => 'Dati e backup';

  @override
  String get sectionUpdates => 'Aggiornamenti e release';

  @override
  String get checkForUpdates => 'Verifica aggiornamenti';

  @override
  String get checkForUpdatesSubtitle => 'Verifica release GitHub';

  @override
  String get checkingForUpdates => 'Verifica release su GitHub in corso...';

  @override
  String get upToDate => 'Aggiornato';

  @override
  String upToDateDesc(String version) {
    return 'repetita è attualmente aggiornata all\'ultima versione: $version.';
  }

  @override
  String get updateAvailable => 'Nuovo aggiornamento disponibile!';

  @override
  String updateAvailableDesc(String version) {
    return 'Una nuova versione di repetita ($version) è disponibile su GitHub.';
  }

  @override
  String get viewOnGitHub => 'Vedi su GitHub';

  @override
  String get updateCheckFailed => 'Impossibile verificare gli aggiornamenti';

  @override
  String get updateCheckFailedDesc =>
      'Verifica la tua connessione internet e riprova.';

  @override
  String get sectionAbout => 'Info e crediti';

  @override
  String get licenseAndCredits => 'Licenza e riconoscimenti';

  @override
  String get licenseSubtitle => 'Licenza MIT • Crediti';

  @override
  String get licenseDialogTitle => 'Licenza MIT';

  @override
  String get licenseCopyright => 'Copyright (c) 2026 repetita';

  @override
  String get viewAllLicenses => 'Tutte le licenze open source';

  @override
  String comingSoonNotice(String feature) {
    return 'Funzionalità $feature disponibile in un prossimo aggiornamento!';
  }

  @override
  String get retry => 'Riprova';

  @override
  String get startStudySession => 'Inizia sessione di studio';

  @override
  String get newCard => 'Nuova carta';

  @override
  String get frontPromptCannotBeEmpty => 'La domanda non può essere vuota';

  @override
  String get backAnswerCannotBeEmpty => 'La risposta non può essere vuota';

  @override
  String get promptHint => 'Inserisci domanda o prompt...';

  @override
  String get answerHint => 'Inserisci risposta...';

  @override
  String get reviewForecastTitle => 'Previsione ripassi a 7 giorni';

  @override
  String get noUpcomingReviews => 'Nessun ripasso programmato.';

  @override
  String get cardStateBreakdown => 'Distribuzione stati carte';

  @override
  String get recallAccuracy => 'Precisione di rievocazione';

  @override
  String get reviewsCompleted => 'Totale completate';

  @override
  String get fullDatabaseBackup => 'Backup completo database (JSON)';

  @override
  String get flashcardsInterchange => 'Interscambio flashcard (CSV)';

  @override
  String get exportJson => 'Esporta JSON';

  @override
  String get restoreJson => 'Ripristina JSON';

  @override
  String get exportCsv => 'Esporta CSV';

  @override
  String get importCsv => 'Importa CSV';

  @override
  String get copyToClipboard => 'Copia negli appunti';

  @override
  String get retention => 'Ritenzione';

  @override
  String get reviews => 'Ripassi';

  @override
  String get undo => 'Annulla';

  @override
  String get undoReview => 'Annulla ripasso';

  @override
  String get suspendCard => 'Sospendi carta';

  @override
  String get unsuspendCard => 'Riattiva carta';

  @override
  String get buryCard => 'Rinvia carta';

  @override
  String get unburyCard => 'Annulla rinvio';

  @override
  String get cardSuspended => 'Carta sospesa';

  @override
  String get cardBuried => 'Carta rinviata a domani';

  @override
  String get suspendedBadge => 'Sospesa';

  @override
  String get buriedBadge => 'Rinviata';

  @override
  String get reviewHeatmap => 'Mappa delle revisioni';

  @override
  String get currentStreak => 'Serie attuale';

  @override
  String daysStreak(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count giorni',
      one: '1 giorno',
    );
    return '$_temp0';
  }

  @override
  String get deleteDeckConfirmTitle => 'Eliminare il mazzo?';

  @override
  String deleteDeckConfirmMessage(String name) {
    return 'Sei sicuro di voler eliminare \"$name\"? Tutte le carte in questo mazzo verranno eliminate.';
  }

  @override
  String get dueBadge => 'Da ripassare';

  @override
  String get totalBadge => 'Totale';

  @override
  String get promptBadge => 'DOMANDA';

  @override
  String get answerBadge => 'RISPOSTA';

  @override
  String get tapToFlipHint => 'Tocca o premi Mostra risposta per girare';

  @override
  String get saveAndAddAnother => 'Salva e aggiungi un\'altra';

  @override
  String get cardSaved => 'Carta salvata';

  @override
  String get insertCloze => 'Cloze [...]';

  @override
  String get insertClozeTooltip =>
      'Racchiudi selezione in testo a scomparsa Cloze';

  @override
  String get cardBackNotes => 'Retro (Note aggiuntive, opzionale)';

  @override
  String clozeBadge(int index) {
    return 'Cloze c$index';
  }

  @override
  String get tags => 'Tag';

  @override
  String get addTag => 'Aggiungi tag';

  @override
  String get newTagHint => 'Inserisci nome tag...';

  @override
  String get filterAll => 'Tutte';

  @override
  String get selectTags => 'Seleziona Tag';

  @override
  String get failedToLoadDecks => 'Impossibile caricare i mazzi';

  @override
  String deckStatsTitle(String deckName) {
    return 'Statistiche di $deckName';
  }

  @override
  String get errorLoadingStats =>
      'Errore durante il caricamento delle statistiche';

  @override
  String get cardOptions => 'Opzioni carta';

  @override
  String get errorLoadingStudySession =>
      'Errore durante il caricamento della sessione di studio';

  @override
  String get backupRestoredSuccess => 'Backup ripristinato con successo!';

  @override
  String get restoreFailed => 'Ripristino fallito';

  @override
  String get exportedCsvTitle => 'CSV Esportato';

  @override
  String get csvExportedSuccess => 'CSV esportato con successo!';

  @override
  String get exportFailed => 'Esportazione fallita';

  @override
  String get createDeckFirstNotice =>
      'Crea prima un mazzo prima di importare le carte.';

  @override
  String importCardsSuccess(int importedCount, int skippedCount) {
    return 'Importate $importedCount carte ($skippedCount ignorate).';
  }

  @override
  String get importFailed => 'Importazione fallita';

  @override
  String get csvSectionDescription =>
      'Esporta o importa carte in formato CSV con campi Fronte e Retro per l\'interscambio con fogli di calcolo e altri strumenti.';

  @override
  String get restoreBackupTitle => 'Ripristina Backup';

  @override
  String get restoreWarning =>
      'Attenzione: Il ripristino di un backup sovrascriverà tutti i mazzi e le carte esistenti.';

  @override
  String get pasteBackupJsonHint => 'Incolla il JSON di backup qui...';

  @override
  String get restore => 'Ripristina';

  @override
  String get importCsvTitle => 'Importa Carte da CSV';

  @override
  String get targetDeck => 'Mazzo di destinazione';

  @override
  String get import => 'Importa';

  @override
  String get copiedToClipboard => 'Copiato negli appunti!';

  @override
  String get customStudy => 'Studio Personalizzato';

  @override
  String get customStudyScope => 'Ambito di Studio';

  @override
  String get customStudyAllCards => 'Tutte';

  @override
  String get customStudyAhead => 'In Anticipo';

  @override
  String get customStudyDaysAhead => 'Giorni in anticipo:';

  @override
  String customStudyDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count giorni',
      one: '1 giorno',
    );
    return '$_temp0';
  }

  @override
  String get selectTag => 'Seleziona tag:';

  @override
  String get noTagsInDeck => 'Nessun tag trovato in questo mazzo.';

  @override
  String get cramModeTitle => 'Modalità Cram (Ripasso Libero)';

  @override
  String get cramModeDesc =>
      'Esercitati sulle carte senza modificare gli intervalli FSRS o la cronologia';

  @override
  String get advanceReviewDesc =>
      'Aggiorna gli intervalli FSRS e registra le recensioni normalmente';

  @override
  String get start => 'Inizia';

  @override
  String get cramSessionTitle => 'Sessione Cram';

  @override
  String get cramBadge => 'CRAM';

  @override
  String get cramCompletedTitle => 'Sessione di ripasso completata!';

  @override
  String get cramCompletedDesc => 'Hai terminato la sessione di ripasso.';

  @override
  String get allCardsReviewedTitle => 'Tutte le carte completate per oggi!';

  @override
  String get greatJobUpcomingReviews =>
      'Ottimo lavoro! Torna più tardi per i prossimi ripassi.';

  @override
  String get backToDeck => 'Torna al mazzo';

  @override
  String cardProgress(int current, int total) {
    return 'Carta $current di $total';
  }

  @override
  String cardsRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rimanenti',
      one: '1 rimanente',
    );
    return '$_temp0';
  }

  @override
  String get create => 'Crea';

  @override
  String get editDeck => 'Modifica Mazzo';

  @override
  String get deckNameHint => 'es., Biologia 101';

  @override
  String get deckNameRequired => 'Il nome del mazzo è obbligatorio';

  @override
  String get nameTooLong => 'Il nome deve contenere al massimo 100 caratteri';

  @override
  String get deckDescriptionHint => 'Descrizione opzionale di questo mazzo';

  @override
  String get themeDarkSubtitle => 'Usa sempre il tema scuro';

  @override
  String get themeLightSubtitle => 'Usa sempre il tema chiaro';

  @override
  String cardsDueForReview(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count carte da ripassare',
      one: '1 carta da ripassare',
    );
    return '$_temp0';
  }

  @override
  String get heatmapLess => 'Meno';

  @override
  String get heatmapMore => 'Più';

  @override
  String reviewsInPeriod(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ripassi nel periodo',
      one: '1 ripasso nel periodo',
    );
    return '$_temp0';
  }

  @override
  String get today => 'Oggi';

  @override
  String get tomorrow => 'Domani';

  @override
  String reminderAtTime(String time) {
    return 'Notifica di ripasso giornaliera alle $time';
  }

  @override
  String rateButtonSemantics(String label, String interval) {
    return 'Valuta $label, prossimo ripasso tra $interval';
  }

  @override
  String get cramRequeue => 'Ripeti';

  @override
  String get cramPass => 'Passa';

  @override
  String get fullBackupJson => 'Backup JSON Completo';

  @override
  String get backupExportedSuccess => 'Backup esportato con successo!';

  @override
  String cardPromptSemantics(String content) {
    return 'Domanda della carta: $content';
  }

  @override
  String cardAnswerSemantics(String content) {
    return 'Risposta della carta: $content';
  }

  @override
  String get ankiImportTitle => 'Pacchetto Anki (.apkg)';

  @override
  String get ankiImportDescription =>
      'Importa mazzi e carte direttamente da pacchetti Anki (.apkg), inclusi modelli Base, Cloze e tag.';

  @override
  String get importAnki => 'Importa Anki (.apkg)';

  @override
  String ankiImportSuccess(int cards, int decks, int tags, int skipped) {
    return 'Importate $cards carte in $decks mazzi ($tags tag creati, $skipped ignorate).';
  }

  @override
  String get pickFile => 'Seleziona File';

  @override
  String get saveToFile => 'Salva su File';

  @override
  String get selectAnkiDestination => 'Destinazione Importazione Anki';

  @override
  String get keepAnkiDecks => 'Mantieni i nomi originali dei mazzi';

  @override
  String get chooseTargetDeck => 'Importa in un mazzo esistente';

  @override
  String get searchCards => 'Cerca carte...';

  @override
  String get noCardsMatchingSearch => 'Nessuna carta corrisponde alla ricerca.';

  @override
  String get fileSavedSuccess => 'File salvato con successo!';

  @override
  String get discardChangesTitle => 'Scartare le modifiche?';

  @override
  String get discardChangesMessage =>
      'Ci sono modifiche non salvate. Sei sicuro di volerle scartare?';

  @override
  String get discard => 'Scarta';

  @override
  String get clearSearch => 'Cancella ricerca';

  @override
  String totalCount(int count) {
    return '$count totale';
  }

  @override
  String systemIntegration(String platform) {
    return 'Integrazione di sistema: $platform';
  }

  @override
  String heatmapReviewTooltip(int count, String date) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ripassi il $date',
      one: '1 ripasso il $date',
    );
    return '$_temp0';
  }

  @override
  String get weekdayMon => 'L';

  @override
  String get weekdayWed => 'M';

  @override
  String get weekdayFri => 'V';

  @override
  String linkCopiedToClipboard(String url) {
    return 'URL della release copiato negli appunti: $url';
  }

  @override
  String errorSavingCard(String error) {
    return 'Errore durante il salvataggio della carta: $error';
  }

  @override
  String get srsAlgorithm => 'Algoritmo SRS';

  @override
  String get fsrsAlgorithmName => 'FSRS (Predefinito)';

  @override
  String get fsrsAlgorithmDesc => 'Modello basato su stabilità';

  @override
  String get sm2AlgorithmName => 'SM-2 (Classico)';

  @override
  String get sm2AlgorithmDesc => 'Classico SuperMemo 2 (standard Anki)';

  @override
  String get examPlan => 'Piano di Studio Esame';

  @override
  String get examDate => 'Data Esame';

  @override
  String get setExamDate => 'Imposta Data Esame';

  @override
  String get clearExamDate => 'Rimuovi Data Esame';

  @override
  String daysRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count giorni rimasti',
      one: '1 giorno rimasto',
      zero: 'Oggi',
    );
    return '$_temp0';
  }

  @override
  String dailyNewTarget(int count) {
    return 'Obiettivo: $count nuove carte/giorno';
  }

  @override
  String estimatedReviews(int count) {
    return '~$count ripassi/giorno';
  }

  @override
  String get unsustainableWorkload =>
      'Carico elevato! Valuta di iniziare prima o ridurre il target di memorizzazione.';

  @override
  String get setDueDate => 'Imposta Data di Scadenza';

  @override
  String get resetProgress => 'Azzera Progressi';

  @override
  String get resetProgressConfirmation =>
      'Sei sicuro di voler azzerare i progressi di questa carta? Tornerà ad essere una carta nuova, ma la cronologia dei ripassi sarà preservata.';

  @override
  String get duplicateCard => 'Crea Copia';

  @override
  String get flag => 'Contrassegno';

  @override
  String get flagNone => 'Nessun Contrassegno';

  @override
  String get flagRed => 'Rosso';

  @override
  String get flagOrange => 'Arancione';

  @override
  String get flagGreen => 'Verde';

  @override
  String get flagBlue => 'Blu';

  @override
  String get filterLeech => 'Sanguisuga';

  @override
  String get filterFlag => 'Contrassegno';

  @override
  String get leechDetectedAlert =>
      'Sanguisuga rilevata! Carta fallita ripetutamente.';

  @override
  String get autoBackups => 'Backup Automatici';

  @override
  String get noAutoBackupsYet => 'Nessun backup automatico ancora presente.';

  @override
  String get restoreBackup => 'Ripristina';

  @override
  String get restoreBackupConfirmation =>
      'Sei sicuro di voler ripristinare questo backup? I dati correnti verranno sostituiti.';

  @override
  String get vacationMode => 'Modalità Vacanza';

  @override
  String get vacationModeActive => 'Attiva • Scadenze congelate';

  @override
  String get vacationModeInactive => 'Disattivata • Studio regolare';

  @override
  String get leechCardsSubtitle => 'Carte fallite spesso';

  @override
  String get generateReverseCard => 'Genera carta inversa (Fronte ↔ Retro)';

  @override
  String get generateReverseCardSubtitle =>
      'Crea due carte collegate scambiando domanda e risposta';

  @override
  String get unburyAllCards => 'Dissotterra tutte le carte';

  @override
  String unburiedCardsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count carte dissotterrate',
      one: '1 carta dissotterrata',
      zero: 'Nessuna carta da dissotterrare',
    );
    return '$_temp0';
  }

  @override
  String get autoBurySiblings => 'Seppellisci sorelle automaticamente';

  @override
  String get autoBurySiblingsSubtitle =>
      'Rimanda le carte collegate a domani durante lo studio';

  @override
  String get typeInAnswer => 'Digita la risposta';

  @override
  String get typeInAnswerHint => 'Scrivi qui la risposta...';

  @override
  String get typeInAnswerYourInput => 'La tua risposta:';

  @override
  String get typeInAnswerToggle => 'Modalità risposta digitata';

  @override
  String get typeInAnswerToggleSubtitle =>
      'Digita la risposta prima di mostrare la carta';

  @override
  String get timeboxReachedTitle => 'Limite sessione raggiunto';

  @override
  String get timeboxReachedMessage =>
      'Il tempo impostato per questa sessione è terminato. Vuoi concludere o continuare a studiare?';

  @override
  String get timeboxing => 'Timeboxing sessione';

  @override
  String timeboxMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minuti',
      one: '1 minuto',
      zero: 'Disabilitato',
    );
    return '$_temp0';
  }

  @override
  String get autoAdvance => 'Avanzamento automatico';

  @override
  String autoAdvanceSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds secondi',
      one: '1 secondo',
      zero: 'Disabilitato',
    );
    return '$_temp0';
  }

  @override
  String get continueStudying => 'Continua a studiare';

  @override
  String get finishSession => 'Concludi sessione';

  @override
  String get exportAllDecksAnki => 'Esporta tutti i mazzi (.apkg)';

  @override
  String get exportDeckAnki => 'Esporta mazzo (.apkg)';

  @override
  String ankiExportSuccess(int count) {
    return 'Esportate $count carte nel pacchetto Anki.';
  }

  @override
  String get cardBrowserTitle => 'Navigatore Carte';

  @override
  String get cardBrowserSearchHint => 'Cerca carte, tag, contenuti...';

  @override
  String get filterAllDecks => 'Tutti i mazzi';

  @override
  String get filterSuspended => 'Sospese';

  @override
  String get filterDue => 'In scadenza';

  @override
  String cardsFoundCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count carte trovate',
      one: '1 carta trovata',
      zero: 'Nessuna carta trovata',
    );
    return '$_temp0';
  }

  @override
  String subdecksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sottomazzi',
      one: '1 sottomazzo',
    );
    return '$_temp0';
  }

  @override
  String get imageNotFound => 'Immagine non trovata';

  @override
  String get insertImage => 'Immagine';

  @override
  String get imageOcclusion => 'Mascheratura Immagine';

  @override
  String get imageOcclusionEditorTitle => 'Editor Mascheratura Immagine';

  @override
  String get imageOcclusionSubtitle =>
      'Crea carte nascondendo parti di un\'immagine';

  @override
  String get drawOcclusionPrompt =>
      'Trascina sull\'immagine per disegnare maschere';

  @override
  String occlusionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count maschere ($count carte)',
      one: '1 maschera (1 carta)',
      zero: 'Nessuna maschera',
    );
    return '$_temp0';
  }

  @override
  String get deleteOcclusionBox => 'Elimina maschera';

  @override
  String get maskLabelHint => 'Etichetta o indizio opzionale...';

  @override
  String get saveOcclusionCards => 'Salva carte';

  @override
  String get cardPreviewTitle => 'Anteprima carta';

  @override
  String get previewFront => 'FRONTE';

  @override
  String get previewBack => 'RETRO';

  @override
  String get emptyField => '(Vuoto)';

  @override
  String get previewMathMarkdownTooltip => 'Anteprima Math & Markdown';

  @override
  String get errorLoadingCards => 'Errore nel caricamento delle carte';

  @override
  String get newCardUnreviewed => 'Nuova carta • Non studiata';

  @override
  String get recordAudioTitle => 'Registrazione audio';

  @override
  String get startRecording => 'Registra';

  @override
  String get stopRecording => 'Ferma';

  @override
  String get playRecording => 'Ascolta';

  @override
  String get stopPlayback => 'Interrompi';

  @override
  String get insertAudio => 'Inserisci audio';

  @override
  String get recordMicTooltip => 'Registra nota vocale';

  @override
  String get microphonePermissionDenied => 'Permesso microfono negato';

  @override
  String get whiteboard => 'Lavagna';

  @override
  String get clearWhiteboard => 'Cancella';

  @override
  String get autoPlayAudio => 'Riproduci audio automaticamente';

  @override
  String get autoPlayAudioSubtitle =>
      'Riproduci automaticamente le note vocali della carta';

  @override
  String get ttsSpeak => 'Ascolta (TTS)';

  @override
  String get autoTts => 'Sintesi vocale offline (TTS)';

  @override
  String get autoTtsSubtitle =>
      'Leggi a voce alta il testo della carta se privo di audio';

  @override
  String get ttsSpeechRate => 'Velocità di lettura';

  @override
  String get syncTitle => 'Zero-Cloud Sync';

  @override
  String get syncSubtitle => 'Syncthing, cartella condivisa, USB';

  @override
  String get syncFolderSection => 'CARTELLA DI SINCRONIZZAZIONE';

  @override
  String get syncNoFolder => 'Nessuna cartella configurata';

  @override
  String get syncFolderActive =>
      'Cartella condivisa attiva per lo scambio dati';

  @override
  String get syncFolderSubtitle =>
      'Seleziona una cartella Syncthing, USB o condivisa';

  @override
  String get syncSelectFolder => 'Scegli cartella';

  @override
  String get syncChangeFolder => 'Cambia cartella';

  @override
  String get syncSelectFolderTitle => 'Seleziona cartella per Zero-Cloud Sync';

  @override
  String get syncRemoveFolder => 'Rimuovi';

  @override
  String get syncInfoText =>
      'Funziona con Syncthing, chiavette USB, Nextcloud, WebDAV o cartelle di rete (SMB). Ogni dispositivo scrive esclusivamente nella propria casella; zero server e zero lock di database.';

  @override
  String get syncStatusSection => 'STATO SINCRONIZZAZIONE';

  @override
  String get syncInProgress => 'Sincronizzazione in corso...';

  @override
  String syncLastSync(String date) {
    return 'Ultimo sync: $date';
  }

  @override
  String get syncNeverSynced => 'Mai sincronizzato';

  @override
  String syncEventsPulled(int count) {
    return 'Eventi acquisiti: $count';
  }

  @override
  String get syncNowButton => 'Sincronizza ora';

  @override
  String syncCompleteSnackbar(int count) {
    return 'Sincronizzazione completata: $count eventi incorporati.';
  }

  @override
  String syncErrorSnackbar(String error) {
    return 'Errore di sincronizzazione: $error';
  }

  @override
  String get cardInfoTitle => 'Info Carta';

  @override
  String get cardInfoNever => 'Mai';

  @override
  String cardInfoNote(int id) {
    return 'Nota #$id';
  }

  @override
  String get cardInfoStability => 'Stabilità';

  @override
  String get cardInfoDifficulty => 'Difficoltà';

  @override
  String get cardInfoReps => 'Ripetizioni';

  @override
  String get cardInfoLapses => 'Dimenticanze';

  @override
  String get cardInfoRetentionCurve => 'Curva di Ritenzione';

  @override
  String cardInfoCurrentRecall(int percent) {
    return 'Probabilità di richiamo attuale: $percent%';
  }

  @override
  String cardInfoTargetDay(String day) {
    return 'La ritenzione scende al 90% al giorno $day';
  }

  @override
  String cardInfoDue(String date) {
    return 'Scadenza: $date';
  }

  @override
  String cardInfoLast(String date) {
    return 'Ultimo: $date';
  }

  @override
  String get filterAllFlags => 'Tutti i flag';

  @override
  String get resetFilters => 'Reimposta filtri';

  @override
  String get studyGesturesTitle => 'Gesti touch in studio';

  @override
  String get studyGesturesEnabledDesc =>
      'Attivi • Swipe & doppio tocco personalizzati';

  @override
  String get studyGesturesDisabledDesc => 'Disattivati';

  @override
  String get fsrsOptimizerSection => 'OTTIMIZZATORE FSRS ON-DEVICE';

  @override
  String get notificationsSection => 'NOTIFICHE';

  @override
  String get replaceExistingData => 'Sostituisci dati esistenti';

  @override
  String get replaceExistingSubtitle =>
      'Cancella i mazzi esistenti e riparti da zero';

  @override
  String get mergeExistingSubtitle =>
      'Mantieni i mazzi esistenti e unisci i dati';

  @override
  String get mergingBackupNotice =>
      'Unione dei dati di backup con mazzi e carte esistenti.';

  @override
  String get jsonPayloadLabel => 'Contenuto JSON';

  @override
  String get csvContentLabel => 'Contenuto CSV';

  @override
  String get tryAdjustingSearch => 'Prova a modificare la ricerca o i filtri.';
}
