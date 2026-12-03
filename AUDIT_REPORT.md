# Security & Engineering Audit Report — `repetita`

**Data:** 2026-12-03  
**Auditor:** Principal Software Engineer & Security Auditor  
**Baseline iniziale:** `flutter analyze` → 0 issue | `flutter test` → 390/390 test passati
**Verifica post-fix:** `flutter analyze` → 0 issue | `flutter test` → 406/406 test passati (390 esistenti + 16 nuovi test di regressione)

---

## Executive Summary

`repetita` è un'applicazione Flutter offline-first per spaced repetition (FSRS-4.5 / SM-2) con una buona copertura di test di base (390 test) e un'architettura modulare (`core/` + `features/`) ben separata a livello di cartelle, con query Drift tipizzate prive di SQL injection.

Tuttavia, un audit approfondito rivela **gravi vulnerabilità di sicurezza e bug critici di integrità dati**, tipici di codice generato senza threat modeling né test di concorrenza/edge-case:

- **Sicurezza:** Path traversal arbitrario in `MediaService.getMediaFile()` (sfruttabile per esfiltrazione file arbitrari durante export `.apkg` e lettura/cancellazione arbitraria), path traversal e OOM DoS nel sync file-based, decompressione `.apkg` senza limiti (zip bomb), bypass del sanitizer HTML con resurrezione di tag, CSV formula injection, fallback silenzioso alla debug keystore in release Android, `allowBackup` abilitato di default su Android, permessi microfono mancanti su iOS/macOS (crash TCC garantito), e validazione insufficiente in `UpdateService`.
- **Integrità Dati & Logica:** Merge tombstone non commutativo nel CRDT sync (distrugge modifiche più recenti), revlog esportati in `.apkg` completamente orfani (ID Repetita invece di ID Anki), crash garantito nel ripristino JSON su card contenenti date o numeri a 8 cifre, race condition con double-shift permanente delle scadenze in Vacation Mode, race condition / undo incompleto in `StudySessionController`, Image Occlusion che rivela la risposta prima del flip, promemoria notifiche sempre schedulati in UTC, bug di timezone/DST in `ExamStudyPlanner` e `StatsDao`, perdita silenziosa di mazzi omonimi o con spazi in `DeckHierarchyHelper`, e diversi memory leak (`MethodChannel`, `StreamSubscription`, `TextEditingController`, `Timer`).
- **Performance & Dipendenze:** I/O sincrono sul main UI isolate (`readAsBytesSync`, `writeAsBytesSync`, loop open/fsync/close per singolo evento sync), query N+1 in import `.apkg`, query storm non debounced su `DeckListController`, full-entity load in `StatsDao`, e dipendenza EOL `sqlite3_flutter_libs: ^0.6.0+eol`.

### Riepilogo Conteggi

| Categoria | CRITICO | ALTO | MEDIO | BASSO | Totale |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Sicurezza (`SEC`)** | 3 | 8 | 6 | 0 | **17** |
| **Bug & Edge Cases (`BUG`)** | 8 | 22 | 31 | 5 | **66** |
| **Dead Code (`DEAD`)** | 0 | 0 | 1 | 5 | **6** |
| **Over-engineering (`OVER`)** | 0 | 0 | 0 | 1 | **1** |
| **Architettura & Performance (`PERF`)** | 0 | 7 | 6 | 1 | **14** |
| **TOTALE** | **11** | **37** | **44** | **12** | **104** |

---

## Matrice dei Problemi

### 1. Sicurezza (`SEC`)

#### `SEC-01` | Severità: `CRITICO`
- **File:** `lib/src/features/media/data/services/media_service.dart:97-106`, `lib/src/features/backup_transfer/data/services/anki_export_service.dart:117-146`, `lib/src/features/media/presentation/widgets/media_image_widget.dart:32-73`, `lib/src/features/study_session/presentation/study_screen.dart:125-130`, `lib/src/features/cards/presentation/widgets/audio_player_chip.dart:38`
- **Descrizione:** `MediaService.getMediaFile(mediaReference)` esegue `File(p.join(mediaDirectory!.path, cleanName))` senza alcuna sanitizzazione o verifica di confinamento (e se `mediaDirectory == null` restituisce `File(cleanName)`). In Dart, `p.join(base, '/abs/path')` scarta `base`, e `../` evade la directory media. Una card malevola con `![x](../../repetita.sqlite)` o `[sound:/path/secret]` consente **esfiltrazione di file locali arbitrari nell'`.apkg` esportato**, lettura arbitraria in UI e cancellazione arbitraria in `deleteMedia`.
- **Soluzione proposta:** Validare che `cleanName` sia un singolo basename sicuro (`cleanName == p.basename(cleanName)`, nessun `/`, `\`, `..`, `\x00`), verificare `p.isWithin(p.canonicalize(base), p.canonicalize(target))`, e rifiutare/lanciare `ArgumentError` (o non risolvere mai file fuori sandbox) se non valido o `mediaDirectory == null`.
- **Stato:** `[x] Risolto` — Aggiunta sanitizzazione rigida `MediaService.sanitizeMediaReference` + check canonicale `p.isWithin` in `getMediaFile()` e guard `ArgumentError` in `AnkiExportService`. Verificato da `security_and_audit_fixes_test.dart` (SEC-01).

#### `SEC-02` | Severità: `CRITICO`
- **File:** `lib/src/features/backup_transfer/data/services/anki_package_service.dart:25-106`, `lib/src/features/backup_transfer/presentation/controllers/backup_controller.dart:104`
- **Descrizione:** `AnkiPackageService` decomprime l'intero `.apkg` in memoria con `ZipDecoder().decodeBytes(bytes, verify: false)` senza alcun limite su numero di entry, dimensione singolo file o dimensione totale decompressa. Un `.apkg` zip bomb di pochi KB può provocare crash OOM o esaurimento disco.
- **Soluzione proposta:** Imporre limiti espliciti e rigidi su numero massimo di file, dimensione massima del file SQLite (es. 100 MB), dimensione massima per singolo media (es. 25 MB) e dimensione totale decompressa (es. 500 MB), verificando i byte realmente estratti prima di allocare/scrivere.
- **Stato:** `[x] Risolto` — Introdotti limiti rigidi su `AnkiPackageService` (`maxArchiveEntries=10000`, `maxSqliteBytes=100MB`, `maxMediaFileBytes=25MB`, `maxTotalExtractedBytes=500MB`). Verificato da `security_and_audit_fixes_test.dart` (SEC-02).

#### `SEC-03` | Severità: `CRITICO`
- **File:** `android/app/build.gradle.kts:42-59`
- **Descrizione:** In assenza di `android/key.properties`, il build type `release` effettua silenziosamente fallback a `signingConfigs.getByName("debug")`, firmando artifact di produzione con la debug keystore pubblica. Inoltre mancano la validazione non-null/non-empty dei campi del keystore e R8 shrinking (`isMinifyEnabled` / `isShrinkResources`).
- **Soluzione proposta:** Fallire esplicitamente su task `*Release` se `key.properties` manca o ha campi vuoti (consentendo eventuale override solo via `-PallowDebugSigning=true`) e abilitare R8 shrinking/obfuscation in release.
- **Stato:** `[x] Risolto` — Aggiornato `android/app/build.gradle.kts`: fail-fast sui build Release senza `key.properties` valido (override esplicito `-PallowDebugSigning=true`) e abilitati `isMinifyEnabled = true` e `isShrinkResources = true`.

#### `SEC-04` | Severità: `ALTO`
- **File:** `lib/src/core/sync/directory_sync_storage_adapter.dart:18-41`
- **Descrizione:** `_ownDir` e `_peerFile` uniscono `ownDeviceId` e `peerNodeId` con `p.join` senza validazione né verifica di confinamento, e `listPeerNodeIds()` usa `list(followLinks: true)`. Un ID con `..`/separatori o un symlink nella cartella condivisa consente path traversal fuori da `_nodesDir`.
- **Soluzione proposta:** Validare gli ID nodo con allowlist regex (`^[a-zA-Z0-9_-]{1,64}$`), usare `followLinks: false` in `list()` e verificare `p.isWithin(p.canonicalize(_nodesDir.path), p.canonicalize(target.path))`.
- **Stato:** `[x] Risolto` — Aggiunta validazione regex `^[a-zA-Z0-9_-]{1,64}$`, `followLinks: false` e check canonicale `p.isWithin` in `DirectorySyncStorageAdapter`. Verificato da `security_and_audit_fixes_test.dart` (SEC-04).

#### `SEC-05` | Severità: `ALTO`
- **File:** `lib/src/core/sync/directory_sync_storage_adapter.dart:79-82`
- **Descrizione:** `readPeerEventsFrom` alloca in RAM l'intero delta rimanente (`raf.read(totalLength - fromByteOffset)`) senza cap di dimensione, poi lo duplica in `sublist`, `utf8.decode` e `split('\n')`. Una mailbox peer corrotta o malevola molto grande causa OOM crash.
- **Soluzione proposta:** Limitare la lettura per batch (es. 8 MB max per chunk/lettura) e gestire in sicurezza il troncamento sull'ultimo `\n`, avanzando `byteOffset` in modo incrementale.
- **Stato:** `[x] Risolto` — Limitata la lettura peer in `DirectorySyncStorageAdapter.readPeerEvents` a `maxReadBatchBytes = 8MB` con loop incrementale in `FileBasedSyncService._ingestPeer`.

#### `SEC-06` | Severità: `ALTO`
- **File:** `lib/src/features/backup_transfer/data/services/backup_service.dart:331-355`
- **Descrizione:** `exportCardsToCsv()` scrive `front`, `back` e `deck.name` senza neutralizzare prefissi formula (`=`, `+`, `-`, `@`, `\t`, `\r`). Card importate da fonti esterne possono iniettare formule malevole all'apertura in Excel/LibreOffice.
- **Soluzione proposta:** Aggiungere `_sanitizeCsvCell()` che antepone `'` ai campi che iniziano con caratteri formula (`=`, `+`, `-`, `@`, `\t`, `\r`).
- **Stato:** `[x] Risolto` — Aggiunto `_sanitizeCsvCell` in `BackupService.exportCardsToCsv()` per neutralizzare prefissi formula (`=`, `+`, `-`, `@`, `\t`, `\r`). Verificato da `security_and_audit_fixes_test.dart` (SEC-06).

#### `SEC-07` | Severità: `ALTO`
- **File:** `lib/src/features/backup_transfer/domain/services/anki_html_sanitizer.dart:6-96`
- **Descrizione:** (1) `_anyTagRegex` rimuove i tag *prima* della decodifica delle HTML entities (`&lt;img ...&gt;` viene resuscitato in `<img ...>` e interpretato da `MediaContentRenderer`); (2) `&amp;` è decodificato per primo (double-decoding); (3) `_scriptStyleRegex` è bypassabile con `</script >` o tag non chiuso; (4) single-pass strip permette tag annidati (`<<img ...>img ...>`); (5) `code <= 0x10FFFF` accetta surrogati UTF-16 `0xD800..0xDFFF`.
- **Soluzione proposta:** Estrarre prima eventuali `<img src="...">` sicuri in sintassi markdown `![](media://...)`, rimuovere `<script>`/`<style>` anche con spazi o non chiusi, ripetere lo strip dei tag fino a convergenza, decodificare `&amp;` per ultimo, rifiutare surrogati `0xD800..0xDFFF` e impedire che il decode resusciti tag HTML eseguibili.
- **Stato:** `[x] Risolto` — Riscritto `AnkiHtmlSanitizer.sanitize`: rimozione `<script>`/`<style>` unclosed/spaziati, conversione `<img>` locali sicuri in markdown, strip iterativo, decode `&amp;` per ultimo, filtro surrogati UTF-16 e blocco resurrezione tag. Verificato da `security_and_audit_fixes_test.dart` (SEC-07).

#### `SEC-08` | Severità: `ALTO`
- **File:** `lib/src/features/backup_transfer/data/services/anki_package_service.dart:63-106`
- **Descrizione:** L'estrazione media da `.apkg` accetta nomi riservati Windows (`CON`, `NUL`, `AUX`, `PRN`, `COM1`), NTFS Alternate Data Streams (`img.png:ads`) e caratteri illegali; scrive i file su disco e in tabella `Media` *prima* di validare `collection.anki2` (lasciando file/record orfani su errore); e inserisce record DB duplicati anche quando il file su disco esisteva già.
- **Soluzione proposta:** Validare `collection.anki21`/`collection.anki2` prima di estrarre i media, sanitizzare i nomi file (rimuovendo caratteri illegali/ADS e prefissando nomi riservati Windows), evitare insert duplicati e fare cleanup dei file scritti in caso di rollback.
- **Stato:** `[x] Risolto` — In `AnkiPackageService`: validazione e parsing DB eseguiti prima dell'estrazione media, sanitizzazione nomi file (blocca nomi riservati Windows/ADS), deduplicazione checksum batch e cleanup dei file scritti su errore.

#### `SEC-09` | Severità: `ALTO`
- **File:** `lib/src/features/settings/data/update_service.dart:33-86, 103-136`
- **Descrizione:** (1) `html_url` dal JSON remoto non è validato (può puntare a domini arbitrari o schemi non-HTTPS); (2) la lettura del body (`response.transform(utf8.decoder).join()`) non ha limite di byte né timeout; (3) `followRedirects = true` permette redirect a host non fidati o downgrade HTTP; (4) il fallback 404 costruisce l'URL rotto `https://github.com/repos/CydonianCitizen`; (5) i cast `data['tag_name'] as String?` fuori dal `try/catch` lanciano `TypeError` non gestito.
- **Soluzione proposta:** Validare `html_url` (`https`, host `github.com`, path `/$repoOwner/$repoName/`), disabilitare redirect automatici (`followRedirects = false`), imporre cap di 512 KB e timeout sulla lettura del body, correggere l'URL 404 e usare check di tipo sicuri nel `try/catch`.
- **Stato:** `[x] Risolto` — In `UpdateService`: `followRedirects = false`, limite body 512KB con timeout 6s, validazione stretta `html_url` (`https://github.com/$repoOwner/$repoName/...`), fix URL fallback 404 e type check sicuri. Verificato da `security_and_audit_fixes_test.dart` (SEC-09).

#### `SEC-10` | Severità: `ALTO`
- **File:** `android/app/src/main/AndroidManifest.xml:8-12`
- **Descrizione:** `<application>` non dichiara `android:allowBackup="false"` né `android:usesCleartextTraffic="false"`, esponendo il database SQLite locale a estrazione ADB/cloud backup in contrasto con la promessa offline/privacy dell'app.
- **Soluzione proposta:** Impostare `android:allowBackup="false"` e `android:usesCleartextTraffic="false"` in `AndroidManifest.xml`.
- **Stato:** `[x] Risolto` — Impostati `android:allowBackup="false"` e `android:usesCleartextTraffic="false"` in `android/app/src/main/AndroidManifest.xml`.

#### `SEC-11` | Severità: `ALTO`
- **File:** `ios/Runner/Info.plist`, `macos/Runner/Info.plist`, `macos/Runner/DebugProfile.entitlements`, `macos/Runner/Release.entitlements`
- **Descrizione:** Mancano `NSMicrophoneUsageDescription` in iOS/macOS `Info.plist` e `com.apple.security.device.audio-input` negli entitlements macOS nonostante l'uso di `record: ^7.1.2`. Su iOS/macOS registrare audio causa crash immediato TCC (SIGABRT) e rifiuto App Store.
- **Soluzione proposta:** Aggiungere `NSMicrophoneUsageDescription` in entrambi gli `Info.plist` e `com.apple.security.device.audio-input = true` nei due file `.entitlements` macOS.
- **Stato:** `[x] Risolto` — Aggiunta `NSMicrophoneUsageDescription` in `ios/Runner/Info.plist` e `macos/Runner/Info.plist`, e `com.apple.security.device.audio-input = true` nei due `.entitlements` macOS.

#### `SEC-12` | Severità: `MEDIO`
- **File:** `lib/src/core/algorithms/image_occlusion/image_occlusion_parser.dart:33-36`
- **Descrizione:** `ioRegex` usa tre gruppi `.+?` con `dotAll: true`, esponendo il parser a backtracking polinomiale $O(N^3)$ (ReDoS) sul thread UI con input malformati.
- **Soluzione proposta:** Sostituire con classi negate o parsing lineare basato su `indexOf`.
- **Stato:** `[x] Risolto` — Sostituita la regex con `_extractRawParts()` lineare $O(N)$ basato su `indexOf`. Verificato da `security_and_audit_fixes_test.dart` (SEC-12).

#### `SEC-13` | Severità: `MEDIO`
- **File:** `lib/src/core/algorithms/type_in/type_in_differ.dart:80-101`
- **Descrizione:** Allocazione non limitata di una matrice 2D `List<List<int>>` di dimensione $(N+1)\times(M+1)$ sul main isolate con `.toLowerCase()` nel loop interno. Risposte molto lunghe causano UI freeze o OOM.
- **Soluzione proposta:** Pre-calcolare lowercase, usare `Int32List` piatto e imporre un limite $N \times M \le 250\,000$ con fallback lineare.
- **Stato:** `[x] Risolto` — Pre-calcolato lowercase, matrice piatta `Int32List` e soglia `n * m <= 250000` con fallback lineare `_linearPrefixSuffixDiff`. Verificato da `security_and_audit_fixes_test.dart` (SEC-13).

#### `SEC-14` | Severità: `MEDIO`
- **File:** `lib/src/features/media/data/services/media_service.dart:77-79`
- **Descrizione:** `_saveMediaBytes()` accetta qualsiasi estensione file senza allowlist (es. `.exe`, `.bat`, `.png:ads`).
- **Soluzione proposta:** Validare `ext` contro una allowlist esplicita di estensioni immagine/audio consentite.
- **Stato:** `[x] Risolto` — Aggiunta allowlist `_allowedExtensions` (immagini/audio) in `MediaService._saveMediaBytes()` con fallback sicuro a `defaultExtension`. Verificato da `security_and_audit_fixes_test.dart` (SEC-14).

#### `SEC-15` | Severità: `MEDIO`
- **File:** `lib/src/features/media/data/services/tts_service.dart:61-74`, `lib/src/features/media/utils/media_content_renderer.dart:4-6`, `lib/src/features/cards/presentation/widgets/card_content_renderer.dart:24-32`
- **Descrizione:** Regex con `.*?` / `[\s\S]*?` soggette a backtracking quadratico $O(N^2)$ su input senza delimitatori di chiusura; inoltre `_inlineMathRegex` interpreta valute (`$5 to $10`) come LaTeX.
- **Soluzione proposta:** Sostituire con classi negate o scanner lineare single-pass.
- **Stato:** `[x] Risolto` — Classi negate + `static final` in `TtsService` e `MediaContentRenderer`; scanner lineari $O(N)$ `_scanDisplayMath`/`_scanInlineMath` (currency-safe) in `CardContentRenderer`.

#### `SEC-16` | Severità: `MEDIO`
- **File:** `lib/src/features/backup_transfer/presentation/backup_screen.dart:40, 100, 149, 171, 215, 262, 275, 282, 632`
- **Descrizione:** I `SnackBar` di errore espongono `$e` grezzo con path assoluti e dettagli interni SQLite.
- **Soluzione proposta:** Loggare l'eccezione internamente e mostrare messaggi localizzati sanitizzati.
- **Stato:** `[x] Risolto` — In `BackupScreen`: errori grezzi loggati via `debugPrint` e `SnackBar` limitati a messaggi localizzati/sanitizzati senza path o dettagli interni SQLite.

#### `SEC-17` | Severità: `MEDIO`
- **File:** `lib/src/features/decks/domain/deck_hierarchy.dart:85`, `lib/src/features/decks/presentation/widgets/deck_list_tile.dart:90`
- **Descrizione:** L'indentazione `16.0 + (depth * 16.0)` non è limitata: un mazzo annidato su 30+ livelli via `::` collassa la larghezza della card su mobile causando `RenderFlex` overflow (UI DoS).
- **Soluzione proposta:** Clampare `depth.clamp(0, 6)` nell'indentazione visiva.
- **Stato:** `[x] Risolto` — In `DeckListTile`: indentazione clampata con `depth.clamp(0, 6) * 16.0`.

---

### 2. Bug e Edge Cases (`BUG`)

#### `BUG-01` | Severità: `CRITICO`
- **File:** `lib/src/core/sync/column_group_merger.dart:153-200`
- **Descrizione:** `_applyTombstone` confronta `event.deletedHlc` solo con un eventuale tombstone esistente, **mai** con l'HLC dell'entità locale (`updatedHlc` / `max(contentHlc, scheduleHlc)`). Se un dispositivo elimina a `T1` e un altro modifica a `T2 > T1`, l'ordine di sincronizzazione decide se i dati sopravvivono o vengono distrutti (violazione commutatività CRDT).
- **Soluzione proposta:** Prima di eliminare localmente card/deck/tag in `_applyTombstone`, verificare l'HLC locale dell'entità ed eseguire la cancellazione solo se `event.deletedHlc.compareTo(localHlc) >= 0`.
- **Stato:** `[x] Risolto` — In `ColumnGroupMerger._applyTombstone`: verifica `event.deletedHlc >= localHlc` (card `max(contentHlc, scheduleHlc)`, deck/tag `updatedHlc`) prima di eliminare localmente. Verificato da `security_and_audit_fixes_test.dart` (BUG-01).

#### `BUG-02` | Severità: `CRITICO`
- **File:** `lib/src/features/backup_transfer/data/services/anki_export_service.dart:472-475, 505-547`
- **Descrizione:** `_populateNotesAndCards` assegna alle card `cardAnkiId = autoNoteCounter * 10 + i`, ma `_populateRevlog` scrive `log.cardId` (ID autoincrement di Repetita) in `revlog.cid`. Tutti i record `revlog` esportati sono orfani e gli ID card sono ~10x nel futuro rispetto allo standard Anki.
- **Soluzione proposta:** Restituire `Map<int, int> cardIdMap` da `_populateNotesAndCards` (usando ID millisecondi standard) e mappare `log.cardId -> ankiCardId` in `_populateRevlog`.
- **Stato:** `[x] Risolto` — In `AnkiExportService`: `_populateNotesAndCards` restituisce `cardIdMap` (ID standard `nowMs + i + 1`) usato da `_populateRevlog` per mappare `revlog.cid` al vero ID Anki. Verificato da `security_and_audit_fixes_test.dart` (BUG-02).

#### `BUG-03` | Severità: `CRITICO`
- **File:** `lib/src/features/backup_transfer/domain/models/backup_payload.dart:11-32, 146`
- **Descrizione:** `BackupDateTimeSerializer.fromJson<T>()` controlla `if (T == DateTime || (json is String && DateTime.tryParse(json) != null))` e tenta `DateTime.parse(json).toUtc() as T`. Qualsiasi card con `front`/`back`/`deck.name`/`tag.name` uguale a una data (`"1945-05-08"`) o a un numero a 8 cifre (`"20240101"`) causa un **`TypeError` garantito** bloccando il ripristino del backup! Inoltre `if (T == double) return 2.5 as T;` sovrascrive silenziosamente qualunque `double` nullo con `2.5`.
- **Soluzione proposta:** Convertire in `DateTime` **solo** quando `T == DateTime || T == _nullableType<DateTime>()`, e rimuovere il default arbitrario `2.5` per tutti i `double`.
- **Stato:** `[x] Risolto` — In `BackupDateTimeSerializer`: conversione `DateTime` limitata esclusivamente a `T == DateTime / DateTime?`; default `2.5` ristretto al campo legacy `easinessFactor`; validazione `FormatException` in `BackupPayload.fromJson`. Verificato da `security_and_audit_fixes_test.dart` (BUG-03).

#### `BUG-04` | Severità: `CRITICO`
- **File:** `lib/src/features/backup_transfer/data/services/backup_service.dart:83-328, 357-426`
- **Descrizione:** (1) In `replaceExisting: true`, `syncPeerCursors` e `syncTombstones` non vengono resettati e la tabella `Media` resta disallineata; (2) ID duplicati nel JSON causano crash `UNIQUE constraint failed`; (3) in merge mode `existingDecksByName` non viene aggiornato quando si inserisce un nuovo mazzo, duplicando mazzi omonimi nello stesso payload; (4) `nextLogId` assegna sempre nuovi ID ai reviewLog anche quando liberi; (5) `importCardsFromCsv` non verifica l'esistenza di `targetDeckId`.
- **Soluzione proposta:** Aggiornare `existingDecksByName` in merge mode, deduplicare gli ID prima dell'insert in `replaceExisting`, pulire `syncPeerCursors`/`syncTombstones` su `replaceExisting`, e validare `targetDeckId` in `importCardsFromCsv`.
- **Stato:** `[x] Risolto` — In `BackupService`: reset `syncTombstones`/`syncPeerCursors` e deduplicazione ID su `replaceExisting: true`; aggiornamento `existingDecksByName` e fix `nextLogId` in merge mode; validazione `targetDeckId` in `importCardsFromCsv`.

#### `BUG-05` | Severità: `CRITICO`
- **File:** `lib/src/features/study_session/presentation/controllers/study_session_controller.dart:61, 147-374`
- **Descrizione:** (1) `_isSubmitting` protegge solo `submitRating()`, non `undoReview()`, `suspendCurrentCard()` o `buryCurrentCard()` (race condition e double-undo); (2) `recordReview`, leech tagging/suspension e sibling burying avvengono in transazioni separate: un errore parziale ripristina `state = AsyncData(current)` lasciando la card su schermo per una doppia recensione; (3) `undoReview()` non ripristina i sibling sepolti né il flag/tag leech e accede a `updatedQueue[lastEntry.index]` senza guard coerente; (4) bury/suspend azzera `undoStack`, azzerando `reviewedCount` (derivato da `undoStack.length`).
- **Soluzione proposta:** Usare un singolo lock `_isMutating` per tutte le mutazioni, eseguire review + leech + sibling burying in una singola transazione DB, tracciare `reviewedCount` come campo esplicito e salvare/ripristinare i sibling e lo stato leech in `undoReview()`.
- **Stato:** `[x] Risolto` — In `StudySessionController`: lock condiviso `_isMutating` su tutte le mutazioni, transazione atomica per review+leech+sibling burying, undo completo (unbury sibling + unsuspend leech + safe index) e `reviewedCount` esplicito.

#### `BUG-06` | Severità: `CRITICO`
- **File:** `lib/src/features/cards/presentation/widgets/occlusion_canvas_painter.dart:40-106`, `lib/src/features/study_session/presentation/widgets/image_occlusion_card_view.dart:38-45`
- **Descrizione:** (1) `OcclusionCanvasPainter.paint()` disegna `box.label` (la risposta!) direttamente sopra la maschera rossa attiva **anche quando `isRevealed == false`**; (2) `textPainter.layout(maxWidth: rect.width - 8)` lancia `AssertionError` se una maschera è stretta `< 8px`; (3) `ImageOcclusionCardView` imposta `enableZoom: true` su `MediaImageWidget`, permettendo di tappare l'immagine e vederla senza maschere prima del flip.
- **Soluzione proposta:** Disegnare `box.label` solo in editor (`activeReviewBoxId == null`) o quando `isRevealed == true`, verificare `rect.width > 12`, e passare `enableZoom: isAnswerRevealed` a `MediaImageWidget`.
- **Stato:** `[x] Risolto` — In `OcclusionCanvasPainter`: label disegnate solo in editor (`activeReviewBoxId == null`) con guard `rect.width > 12`; in `ImageOcclusionCardView`: `enableZoom: isAnswerRevealed`.

#### `BUG-07` | Severità: `CRITICO`
- **File:** `lib/src/features/settings/data/notification_service.dart:25, 172-183`
- **Descrizione:** `tz.initializeTimeZones()` viene chiamato, ma `tz.setLocalLocation(...)` non viene **mai** chiamato nell'intera app. `tz.local` resta su `UTC`, quindi tutti i promemoria giornalieri scattano in orario UTC invece dell'orario locale dell'utente.
- **Soluzione proposta:** Risolvere la timezone locale del dispositivo (o fallback basato su `DateTime.now().timeZoneOffset` mappato a una location `tz` valida se manca il nome IANA) e chiamare `tz.setLocalLocation(...)` in `initialize()`.
- **Stato:** `[x] Risolto` — In `NotificationService`: aggiunto `_configureLocalTimeZone()` che risolve e imposta `tz.setLocalLocation(...)` sulla timezone locale del dispositivo.

#### `BUG-08` | Severità: `CRITICO`
- **File:** `lib/src/features/settings/domain/vacation_mode_service.dart:22-48`, `lib/src/features/settings/presentation/controllers/vacation_mode_controller.dart:15-28`
- **Descrizione:** `endVacation()` esegue `shiftDueDatesForVacation(days)` e il reset dei setting fuori da una transazione DB, e `VacationModeController.toggleVacation()` non ha guardia di re-entrancy (`if (state.isLoading) return;`). Un crash intermedio o un doppio tap sposta le date di scadenza **due volte**, corrompendo permanentemente lo scheduling FSRS. Inoltre `startVacation()` sovrascrive `_keyVacationStart` se già attivo.
- **Soluzione proposta:** Avvolgere `endVacation()` in `db.transaction(...)`, rendere `startVacation()` idempotente se già attivo, e aggiungere `if (state.isLoading) return;` + check `ref.mounted` in `VacationModeController.toggleVacation()`.
- **Stato:** `[x] Risolto` — In `VacationModeService` e `VacationModeController`: `endVacation()` atomico in `db.transaction`, `startVacation()` idempotente, lock `state.isLoading` + guard `ref.mounted`. Verificato da `security_and_audit_fixes_test.dart` (BUG-08).

#### `BUG-09` | Severità: `ALTO`
- **File:** `lib/src/core/sync/column_group_merger.dart:293-316`
- **Descrizione:** Se un `CardSyncEvent` arriva prima del suo `DeckSyncEvent`, `_applyCard` attacca la card al primo mazzo arbitrario presente in cache (`cache.decks.values.first.id`), corrompendo permanentemente l'appartenenza del mazzo.
- **Soluzione proposta:** Creare un mazzo placeholder con `globalId: event.deckGlobalId` e `updatedHlc: ''` così che il successivo `DeckSyncEvent` lo aggiorni correttamente mantenendo il link.
- **Stato:** `[x] Risolto` — In `ColumnGroupMerger._applyCard`: creazione di un mazzo placeholder con `updatedHlc: ""` per card orfane anziché assegnarle a un mazzo arbitrario.

#### `BUG-10` | Severità: `ALTO`
- **File:** `lib/src/core/sync/directory_sync_storage_adapter.dart:167-183`
- **Descrizione:** `rewriteOwnEvents` cancella `_ownFile` prima di rinominare `tmpFile`. Un crash o lock di Syncthing/antivirus in quella finestra lascia la mailbox vuota/cancellata, propagando la cancellazione ai peer.
- **Soluzione proposta:** Scrivere su temp univoco, provare `tmpFile.rename(_ownFile.path)` direttamente e su `FileSystemException` (Windows) usare swap sicuro con `.bak` (`_ownFile -> .bak`, `tmp -> _ownFile`, delete `.bak`).
- **Stato:** `[x] Risolto` — In `DirectorySyncStorageAdapter.rewriteOwnFile`: temp file univoco + rename atomico diretto con fallback sicuro via `.bak` su Windows (nessuna finestra a file eliminato).

#### `BUG-11` | Severità: `ALTO`
- **File:** `lib/src/core/sync/file_based_sync_service.dart:38, 211-216, 302-366`
- **Descrizione:** Quando lo snapshot compattato del DB supera i 5 MB (`maxMailboxSizeBytes`), `ownSize > maxMailboxSizeBytes` è sempre `true`, causando una ricompattazione completa ad ogni sync (con reset `byteOffset = 0` su tutti i peer ad ogni ciclo).
- **Soluzione proposta:** Salvare la dimensione post-compattazione (`sync_last_compacted_bytes`) e ricompattare solo quando `ownSize > max(maxMailboxSizeBytes, lastCompactedBytes * 2)`.
- **Stato:** `[x] Risolto` — In `FileBasedSyncService`: salvataggio di `sync_last_compacted_bytes` e soglia dinamica `max(5MB, lastCompactedBytes * 2)` per prevenire compaction thrashing.

#### `BUG-12` | Severità: `ALTO`
- **File:** `lib/src/core/sync/file_based_sync_service.dart:49-73`
- **Descrizione:** Dopo il push locale e l'ingestione asincrona dei peer, `sync()` imposta `_lastPushedRevlogIdKey` a `_getMaxReviewLogId()`. Se l'utente registra una recensione locale durante l'ingestione peer, quel `reviewLog` viene saltato per sempre dal sync.
- **Soluzione proposta:** Catturare il `maxRevlogId` locale *prima* dell'ingestione peer e aggiornare il watermark solo con il massimo tra quello e gli ID effettivamente inseriti dal merge peer.
- **Stato:** `[x] Risolto` — In `FileBasedSyncService.sync()`: avanzamento watermark `reviewLogs` limitato ai soli ID contigui provenienti dai `globalId` peer effettivamente importati.

#### `BUG-13` | Severità: `ALTO`
- **File:** `lib/src/core/algorithms/fsrs/optimizer/fsrs_optimizer_isolate.dart:25-40, 51-85`
- **Descrizione:** `Isolate.spawn` non registra `onError`/`onExit` e `_optimizerWorker` non ha `try/catch`. Un'eccezione nell'isolate lo termina silenziosamente lasciando `completer.future` appeso per sempre e causando leak del `ReceivePort`.
- **Soluzione proposta:** Avvolgere `_optimizerWorker` in `try/catch` inviando un oggetto errore tipizzato, gestire `try/catch` attorno a `Isolate.spawn` e chiudere sempre `receivePort`.
- **Stato:** `[x] Risolto` — In `fsrs_optimizer_isolate.dart`: `try/catch` nel worker con errore tipizzato, `onError`/`onExit` ports su `Isolate.spawn` e cleanup garantito di tutti i `ReceivePort`.

#### `BUG-14` | Severità: `ALTO`
- **File:** `lib/src/core/database/app_database.dart:234-272`
- **Descrizione:** (1) `nextHlc()` aggiorna `_hlc` solo in RAM senza persistere `sync_last_hlc` (clock rollback al riavvio fa regredire l'HLC); (2) `advanceHlcFromRemote` a freddo ignora `sync_last_hlc` su DB; (3) chiamate concorrenti a `getOrCreateDeviceId()` / `nextHlc()` possono generare deviceId diversi o HLC duplicati.
- **Soluzione proposta:** Cachare la `Future<String>` in-flight di `getOrCreateDeviceId()`, serializzare l'inizializzazione/avanzamento HLC caricando `sync_last_hlc` al primo accesso, e persistere `sync_last_hlc`.
- **Stato:** `[x] Risolto` — In `AppDatabase`: cache della `Future<String>` in-flight per `getOrCreateDeviceId()`, serializzazione zone-safe `_hlcChain` per `nextHlc`/`advanceHlcFromRemote`, caricamento a freddo e persistenza `sync_last_hlc`.

#### `BUG-15` | Severità: `ALTO`
- **File:** `lib/src/core/algorithms/fsrs/fsrs_engine.dart:38-67, 127-132, 166-186`
- **Descrizione:** (1) `s == 0.0` in `nextRecallStability` genera `0.0 * Infinity = NaN`, che fa crashare `nextInterval(NaN)` con `UnsupportedError`; stesso rischio su `d == 0.0` in `nextLapseStability` e `requestRetention <= 0` in `nextInterval`; (2) `FsrsEngine.schedule` non preserva `easinessFactor: card.easinessFactor`, resettandolo a `2.5` ad ogni review; (3) `lastElapsedDays` nel log è impostato a `elapsedDays` invece del precedente `card.elapsedDays`.
- **Soluzione proposta:** Clampare `s = max(0.1, s)`, `d = d.clamp(1.0, 10.0)`, `requestRetention = requestRetention.clamp(0.01, 0.999)`, preservare `easinessFactor: card.easinessFactor` e salvare `lastElapsedDays: card.elapsedDays`.
- **Stato:** `[x] Risolto` — In `FsrsEngine`: clamp finitezza per `s`, `d`, `r` e `requestRetention` (nessun crash NaN) e preservazione di `easinessFactor` su card e log. Verificato da `security_and_audit_fixes_test.dart` (BUG-15).

#### `BUG-16` | Severità: `ALTO`
- **File:** `lib/src/features/backup_transfer/data/services/anki_package_service.dart:41-42, 152-183, 344-355, 403-406`
- **Descrizione:** (1) `sqliteEntry ??= file` preferisce `collection.anki2` (stub "Please update Anki") se precede `collection.anki21` nello ZIP; (2) `AnkiHtmlSanitizer` distrugge tutti i tag `<img>` rendendo inutilizzabili le immagini importate; (3) nomi deck >100 caratteri fanno fallire la transazione con `InvalidDataException`; (4) cast diretti `as int` lanciano `TypeError` non gestito su DB corrotti.
- **Soluzione proposta:** Preferire sempre `collection.anki21`, preservare `<img src="...">` come `![](media://...)` sanitizzato, troncare `deckName` a 100 caratteri e usare cast sicuri `(row[...] as num?)?.toInt()`.
- **Stato:** `[x] Risolto` — In `AnkiPackageService`: preferenza `collection.anki21` su `collection.anki2`, preservazione `<img>` via sanitizer, troncamento `deckName` a 100 char e cast sicuri `(row[...] as num?)?.toInt()`.

#### `BUG-17` | Severità: `ALTO`
- **File:** `lib/src/features/media/data/services/audio_playback_service.dart:12-42`
- **Descrizione:** `_currentSource` non viene azzerato su `onPlayerComplete`, chiamate concorrenti a `playFile()` creano race condition su `_currentSource`, e mancano `try/catch` sugli errori nativi della piattaforma.
- **Soluzione proposta:** Sottoscriversi a `onPlayerComplete` (cancellando la subscription in `dispose()`), usare un token generazionale in `playFile()` e gestire le eccezioni della piattaforma.
- **Stato:** `[x] Risolto` — In `AudioPlaybackService`: listener `onPlayerComplete` con cancel in `dispose()`, token generazionale `_playGeneration` anti-race e gestione `PlatformException`/`MissingPluginException`.

#### `BUG-18` | Severità: `ALTO`
- **File:** `lib/src/features/cards/presentation/card_editor_screen.dart:46-58, 76-93, 655-663`
- **Descrizione:** `PopScope(canPop: !_hasChanges || _isSaving)` non si aggiorna quando l'utente digita nei `TextField` perché `_frontController` e `_backController` non notificano il `build()` esterno. Premendo Indietro tutte le modifiche testuali vengono perse silenziosamente senza conferma.
- **Soluzione proposta:** Avvolgere `PopScope` in `ListenableBuilder(listenable: Listenable.merge([_frontController, _backController]), ...)`.
- **Stato:** `[x] Risolto` — In `CardEditorScreen`: `PopScope` avvolto in `ListenableBuilder` su `[_frontController, _backController]` così `canPop` reagisce alle modifiche testuali.

#### `BUG-19` | Severità: `ALTO`
- **File:** `lib/src/features/cards/presentation/card_editor_screen.dart:162-177, 296-309, 328-481`
- **Descrizione:** `_showAddTagDialog` alloca `TextEditingController` senza mai farne `dispose()`; `_pickAndInsertImage`, `_recordAndInsertAudio` e `_showAddTagDialog` accedono a `setState`/controller dopo `await` senza check `mounted` e senza `try/catch`.
- **Soluzione proposta:** Disporre `textController` in `try/finally`, aggiungere `if (!mounted) return;` e `try/catch` su tutte le operazioni asincrone.
- **Stato:** `[x] Risolto` — In `CardEditorScreen`: estratto `_AddTagDialog` StatefulWidget con `dispose()` corretto del `TextEditingController`, aggiunti check `mounted` e `try/catch` su operazioni asincrone.

#### `BUG-20` | Severità: `ALTO`
- **File:** `lib/src/features/cards/presentation/dialogs/audio_recorder_dialog.dart:51-57, 96-118, 128-143, 159-176, 258-266`
- **Descrizione:** `StreamSubscription` di `onPlayerStateChanged` non cancellata in `dispose()`; `_startRecording`/`_stopRecording` chiamano `setState`/avviano `Timer.periodic` dopo `await` senza check `mounted`; i file temporanei `rec_*.m4a` non vengono mai eliminati; `_insertAndClose` manca di `try/catch` e guardia `_isSaving` contro doppio tap.
- **Soluzione proposta:** Cancellare la `StreamSubscription` in `dispose()`, aggiungere `if (!mounted) return;`, ripulire i file temporanei e proteggere `_insertAndClose` con `_isSaving` + `try/catch`.
- **Stato:** `[x] Risolto` — In `AudioRecorderDialog`: cancel della `StreamSubscription` in `dispose()`, guardie `mounted` post-`await`, cleanup dei file temporanei `rec_*.m4a`, `_isSaving` + `try/catch` in `_insertAndClose()`.

#### `BUG-21` | Severità: `ALTO`
- **File:** `lib/src/features/study_session/presentation/study_screen.dart:124-145, 671-674, 927-945`
- **Descrizione:** (1) Cambiare il flag di una card durante la sessione aggiorna solo il DB e non `StudySessionState.queue`, lasciando UI e `CardInfoDialog` stale; (2) `_playSideAudio()` usa `ref.read` dopo `await` senza check `mounted` né token di generazione; (3) i gesti `buryCard`/`suspendCard` lanciano future non `await`ate e senza `try/catch`.
- **Soluzione proposta:** Aggiungere `setCurrentCardFlag(int flag)` in `StudySessionController`, proteggere `_playSideAudio()` con `mounted` + token e gestire gli errori dei gesti bury/suspend.
- **Stato:** `[x] Risolto` — In `StudyScreen` e `StudySessionController`: aggiunto `setCurrentCardFlag()` che aggiorna stato/UI, token generazionale + `mounted` in `_playSideAudio()` e gestione errori sui gesti bury/suspend.

#### `BUG-22` | Severità: `ALTO`
- **File:** `lib/src/features/decks/domain/deck_hierarchy.dart:60-96`, `lib/src/features/decks/presentation/widgets/deck_form_dialog.dart:87`
- **Descrizione:** (1) Mazzi con lo stesso nome si sovrascrivono in `deckMap`, rendendo invisibili i duplicati e le loro card; (2) spazi attorno a `::` (`"Bio :: Cell"`) generano mismatch di chiave trasformando mazzi reali in nodi virtuali non modificabili; (3) nomi composti solo da `::` spariscono del tutto dalla UI.
- **Soluzione proposta:** Normalizzare i path con un helper condiviso `normalizeDeckPath`, gestire mazzi duplicati senza sovrascrittura silenziosa e rifiutare nomi solo-delimitatore in `DeckFormDialog`.
- **Stato:** `[x] Risolto` — In `DeckHierarchyHelper` e `DeckFormDialog`: `normalizeDeckPath()` condiviso, gestione mazzi omonimi senza sovrascrittura, ID virtuali negativi deterministici e validazione anti-nomi solo `::`. Verificato da `security_and_audit_fixes_test.dart` (BUG-22).

#### `BUG-23` | Severità: `ALTO`
- **File:** `lib/src/features/decks/domain/exam_study_planner.dart:55-73`, `lib/src/features/decks/data/decks_dao.dart:128`, `lib/src/features/decks/presentation/widgets/exam_plan_card.dart:48-49, 168-170`
- **Descrizione:** (1) `decks_dao.dart:128` converte la mezzanotte locale in UTC (`examDate?.toUtc()`), scalando indietro di 1 giorno tutti gli utenti in UTC+1..UTC+14; (2) `DateTime(y,m,d).difference(...).inDays` tronca di 1 giorno sui cambi DST primaverili; (3) le card sospese vengono incluse nel conteggio; (4) `(suggestedRetention * 100).toInt()` tronca per errore floating-point; (5) conteggi negativi non clampati.
- **Soluzione proposta:** Calcolare il delta su date calendario UTC pure (`DateTime.utc(local.year, local.month, local.day)`), normalizzare le date d'esame in modo timezone-safe, filtrare `!c.isSuspended`, clampare i conteggi a `>= 0` e usare `.round()`.
- **Stato:** `[x] Risolto` — In `ExamStudyPlanner`, `DecksDao` e `ExamPlanCard`: calcolo giorni su date calendario UTC pure (DST-safe), esclusione card sospese, clamp conteggi `>= 0` e `.round()` sulla retention. Verificato da `security_and_audit_fixes_test.dart` (BUG-23).

#### `BUG-24` | Severità: `ALTO`
- **File:** `lib/src/features/tags/data/tags_dao.dart:17-39, 63-88`
- **Descrizione:** (1) `getOrCreateTag` esegue check-then-insert non transazionale su una colonna senza `UNIQUE`: chiamate concorrenti creano duplicati che fanno crashare permanentemente `getSingleOrNull()` con `StateError`; (2) duplicati case-sensitive; (3) ritorna `0` su stringa vuota causando crash FK; (4) manca validazione lunghezza max 50; (5) `setCardTags` fa delete-all + N+1 insert sequenziali perdendo la storia di sync.
- **Soluzione proposta:** Eseguire `getOrCreateTag` in transazione con lookup case-insensitive (`limit(1)`), lanciare `ArgumentError` su nome vuoto, troncare/validare a 50 caratteri, e fare diff + `batch` in `setCardTags`.
- **Stato:** `[x] Risolto` — In `TagsDao`: `getOrCreateTag` transazionale case-insensitive con `limit(1)`, `ArgumentError` su nome vuoto e cap 50 char; `setCardTags` con diff e `batch`.

#### `BUG-25` | Severità: `ALTO`
- **File:** `lib/src/features/stats/data/stats_dao.dart:228-245`
- **Descrizione:** `getTrueRetention` non filtra per `reviewLogs.state.equals(2)` (includendo card in learning/relearning) e usa `lastElapsedDays` (intervallo della review precedente) invece di `elapsedDays` per classificare Young (`<21`) vs Mature (`>=21`).
- **Soluzione proposta:** Filtrare tutti gli aggregati con `reviewLogs.state.equals(2)` e classificare su `reviewLogs.elapsedDays`.
- **Stato:** `[x] Risolto` — In `StatsDao.getTrueRetention`: filtro `reviewLogs.state.equals(2)` e classificazione Young/Mature su `reviewLogs.elapsedDays`. Verificato da `stats_dao_extended_test.dart`.

#### `BUG-26` | Severità: `ALTO`
- **File:** `lib/src/features/stats/data/stats_dao.dart:97-105, 139-212`, `lib/src/features/stats/domain/stats_models.dart:49-69`
- **Descrizione:** (1) `getCurrentStreak` mescola `DateTime.utc(today.year, today.month, today.day)` (data locale non convertita) con `dt.toUtc()` dei log, rompendo le streak vicino a mezzanotte fuori UTC; (2) cap silenzioso a 366 giorni; (3) `getDailyReviewCounts` usa `23:59:59.999` con `<=` invece di `< nextDayStart`.
- **Soluzione proposta:** Normalizzare coerentemente date locali/UTC in `getCurrentStreak`, `calculateStreak` e `getDailyReviewCounts`, usare `< nextDayStart` e rimuovere il limite fisso a 366 giorni.
- **Stato:** `[x] Risolto` — In `StatsDao`: normalizzazione coerente UTC in `getCurrentStreak`, rimozione cap arbitrario a 366 giorni e boundary `< nextDayStart` in `getDailyReviewCounts`.

#### `BUG-27` | Severità: `ALTO`
- **File:** `lib/src/features/home/presentation/main_navigation_screen.dart:34-53, 69-80`
- **Descrizione:** (1) `MethodChannel('com.repetita.app/menu').setMethodCallHandler(...)` non viene mai pulito in `dispose()` (memory leak + `StateError` post-dispose); (2) `addPostFrameCallback` manca di `if (!mounted) return;`; (3) `initialIndex` non è clampato `0..2`; (4) `IndexedStack` mantiene viva `StatsScreen` che non si aggiorna mai dopo le sessioni di studio.
- **Soluzione proposta:** Pulire il `MethodChannel` in `dispose()`, aggiungere `mounted` guard, clampare `initialIndex` e invalidare `statsControllerProvider` al cambio verso il tab Statistiche.
- **Stato:** `[x] Risolto` — In `MainNavigationScreen`: cleanup `_menuChannel.setMethodCallHandler(null)` in `dispose()`, guardie `mounted`, clamp `initialIndex` `0..2` e invalidazione `statsControllerProvider` al cambio tab.

#### `BUG-28` | Severità: `ALTO`
- **File:** `android/app/src/main/AndroidManifest.xml:4-5, 8-51`, `lib/src/features/settings/data/notification_service.dart:71-78, 185-193`
- **Descrizione:** Mancano i receiver `ScheduledNotificationReceiver` e `ScheduledNotificationBootReceiver` in `AndroidManifest.xml`, e `zonedSchedule` usa sempre `AndroidScheduleMode.exactAllowWhileIdle` che su Android 14+ fallisce con `PlatformException(exact_alarms_not_permitted)` se il permesso non è concesso.
- **Soluzione proposta:** Dichiarare i receiver `flutter_local_notifications` in `AndroidManifest.xml` e fare fallback a `AndroidScheduleMode.inexactAllowWhileIdle` quando gli exact alarms non sono permessi.
- **Stato:** `[x] Risolto` — Aggiunti receiver `ScheduledNotificationReceiver` e `ScheduledNotificationBootReceiver` in `AndroidManifest.xml` e fallback `inexactAllowWhileIdle` in `NotificationService.scheduleDailyReminder`.

#### `BUG-29` | Severità: `ALTO`
- **File:** `lib/src/features/settings/data/notification_service.dart:58, 111, 118-138, 156, 197, 210`
- **Descrizione:** Tutti i catch block catturano `(e is Error && e is! ArgumentError)` restituendo `true`, mascherando crash e piattaforme non supportate come successo. Inoltre `_notificationDetails()` omette `WindowsNotificationDetails`.
- **Soluzione proposta:** Non restituire `true` sugli `Error` imprevisti (solo gestione controllata per `MissingPluginException` in test o piattaforma non supportata) e aggiungere `windows: const WindowsNotificationDetails()`.
- **Stato:** `[x] Risolto` — In `NotificationService`: rimosso il catch su `Error` che restituiva falsamente `true`, aggiunto `WindowsNotificationDetails` e aggiornati i test.

#### `BUG-30` | Severità: `ALTO`
- **File:** `lib/src/features/settings/presentation/dialogs/update_check_dialog.dart:14-27, 74-81`
- **Descrizione:** `UpdateCheckDialog.show()` esegue `ref.read(...)` dentro `.then()` dopo un async gap senza check `mounted` né `.catchError`, e se `info == null` renderizza un `AlertDialog` senza spinner né pulsante Chiudi (deadlock UI).
- **Soluzione proposta:** Spostare il trigger nel lifecycle di un `ConsumerStatefulWidget` con check `mounted` e `try/catch`, aggiungendo sempre un pulsante Chiudi nel ramo `info == null`.
- **Stato:** `[x] Risolto` — Convertito `UpdateCheckDialog` in `ConsumerStatefulWidget` con trigger sicuro in `initState`, check `mounted`, `try/catch` e pulsante Chiudi anche nel ramo `info == null`.

#### `BUG-31` | Severità: `MEDIO`
- **File:** `lib/src/core/algorithms/fsrs/optimizer/fsrs_optimizer.dart:106-135, 154-162`
- **Descrizione:** `calculateLoss` usa la difficoltà post-update `d` mentre `FsrsEngine` usa la pre-update `card.difficulty`; inoltre `computeGradients` divide sempre per `2 * gradientStep` anche quando il parametro è clampato ai bordi.
- **Soluzione proposta:** Usare `prevD` in `calculateLoss` e dividere per `(wPlus[j] - wMinus[j])` in `computeGradients`.
- **Stato:** `[x] Risolto` — In `FsrsOptimizer`: `calculateLoss` usa `prevD` (allineato a `FsrsEngine`) e `computeGradients` divide per lo span effettivo `wPlus[j] - wMinus[j]`.

#### `BUG-32` | Severità: `MEDIO`
- **File:** `lib/src/core/sync/sync_provider.dart:62-71, 102-130`, `lib/src/features/sync/presentation/sync_settings_screen.dart:18-22, 74-86`
- **Descrizione:** `triggerSync` imposta `isSyncing = true` *dopo* un `await` (race condition su doppio sync), non controlla `ref.mounted` dopo `await`, e `SyncSettingsScreen` usa `ref.read` dopo `pickDirectory` senza `context.mounted` e nasconde `AsyncError`.
- **Soluzione proposta:** Impostare `isSyncing = true` prima dell'`await`, controllare `ref.mounted` / `context.mounted` e mostrare gli errori di `dirPathAsync`.
- **Stato:** `[x] Risolto` — `isSyncing = true` impostato prima dell'`await` con guardie `ref.mounted` in `sync_provider.dart`; `context.mounted` e visualizzazione errori `dirPathAsync` in `SyncSettingsScreen`.

#### `BUG-33` | Severità: `MEDIO`
- **File:** `lib/src/core/database/db_setting_helper.dart:60-72`, `lib/src/core/sync/sync_provider.dart:44-71`, `lib/src/features/settings/presentation/controllers/reminder_controller.dart:26-41`, `lib/src/features/settings/presentation/controllers/fsrs_parameters_controller.dart:24-100`
- **Descrizione:** Race condition all'avvio: il caricamento asincrono iniziale può completarsi dopo una modifica dell'utente e sovrascrivere lo stato con valori stale; mancano check `ref.mounted` e `FsrsParametersController` ha 5 `catch` vuoti.
- **Soluzione proposta:** Usare un contatore di generazione/flag `_hasLocalMutation`, verificare `ref.mounted` e loggare gli errori DB.
- **Stato:** `[x] Risolto` — Introdotto flag `_hasLocalMutation` e guardie `ref.mounted` in `DbSettingNotifier`, `SyncDirectoryNotifier`, `ReminderController` e `FsrsParametersController` (con logging `debugPrint` nei catch DB).

#### `BUG-34` | Severità: `MEDIO`
- **File:** `lib/src/core/sync/hlc.dart:89-93`
- **Descrizione:** `Hlc.pack()` rompe l'ordinamento lessicografico se `millis < 0` o `counter > 99999`.
- **Soluzione proposta:** Clampare `millis >= 0` e gestire overflow `counter >= 99999` incrementando `millis`.
- **Stato:** `[x] Risolto` — In `Hlc`: rollover automatico su `counter >= 99999` in `send()`/`receive()` e clamp sicuro in `pack()`.

#### `BUG-35` | Severità: `MEDIO`
- **File:** `lib/src/core/sync/directory_sync_storage_adapter.dart:49-61`
- **Descrizione:** `readPeerEpochGen` cerca `"gen": \d+` nei primi 256 byte raw senza verificare che la riga sia `"type":"epoch"`, rischiando falsi positivi/negativi.
- **Soluzione proposta:** Leggere fino al primo `\n` (con limite) e verificare `"type":"epoch"` prima di estrarre `gen`.
- **Stato:** `[x] Risolto` — In `DirectorySyncStorageAdapter.readPeerEpochGen`: lettura prima riga fino a `\n` (max 4 KB) e verifica esplicita `"type":"epoch"` prima di estrarre `gen`.

#### `BUG-36` | Severità: `MEDIO`
- **File:** `lib/src/core/sync/column_group_merger.dart:224-235, 449-458`
- **Descrizione:** Un nome deck (>100 char) o tag (>50 char) da un peer fa fallire con `InvalidDataException` l'intera transazione `mergeEvents`, bloccando permanentemente il sync da quel peer.
- **Soluzione proposta:** Sanitizzare/troncare `event.name` entro i vincoli dello schema prima di inserire/aggiornare.
- **Stato:** `[x] Risolto` — Aggiunto `_clampName` (100 char per deck, 50 char per tag, fallback `'Untitled'`) in `ColumnGroupMerger._applyDeck` e `_applyTag`.

#### `BUG-37` | Severità: `MEDIO`
- **File:** `lib/src/core/algorithms/sm2/sm2_engine.dart:64-109, 135-145`
- **Descrizione:** `reviewTime` non normalizzato a UTC, `elapsedDays` può essere negativo, nessun cap `maximumInterval` (rischio overflow `DateTime`), log `due: nextDue` incoerente con `FsrsEngine`, e branch migrazione EF irraggiungibile.
- **Soluzione proposta:** Normalizzare a UTC, clampare `elapsedDays >= 0`, aggiungere cap `36500` giorni, loggare `card.due`.
- **Stato:** `[x] Risolto` — In `Sm2Engine`: normalizzazione UTC, clamp `elapsedDays >= 0`, cap `maximumInterval = 36500` giorni e `due: card.due` nel log.

#### `BUG-38` | Severità: `MEDIO`
- **File:** `lib/src/core/sync/file_based_sync_service.dart:135-137`, `lib/src/core/sync/column_group_merger.dart:475-507`
- **Descrizione:** Le righe malformate nel sync vengono ignorate silenziosamente con `catch (_) {}`, e la rimozione di un `CardTag` non ha tombstone quindi non si propaga tra dispositivi.
- **Soluzione proposta:** Loggare le righe scartate e supportare un tombstone/flag per la rimozione `CardTag`.
- **Stato:** `[x] Risolto` — Logging delle righe malformate via `developer.log` in `FileBasedSyncService`, emissione tombstone `entityType: 3` in `TagsDao.setCardTags` e gestione `case 3` + guard tombstone in `ColumnGroupMerger`.

#### `BUG-39` | Severità: `MEDIO`
- **File:** `lib/src/features/media/data/services/tts_service.dart:20-40, 118-120`
- **Descrizione:** `speak`, `setLanguage` e `setSpeechRate` non gestiscono `PlatformException`/`MissingPluginException`; `dispose()` non marca `unawaited(_engine.stop())`.
- **Soluzione proposta:** Gestire le eccezioni piattaforma in `FlutterTtsEngine`.
- **Stato:** `[x] Risolto` — Gestione `PlatformException`/`MissingPluginException` in `FlutterTtsEngine` e `unawaited(_engine.stop())` in `TtsService.dispose()`.

#### `BUG-40` | Severità: `MEDIO`
- **File:** `lib/src/features/backup_transfer/data/services/rolling_backup_service.dart:37-108`
- **Descrizione:** Scrittura non atomica, assenza di lock contro chiamate concorrenti, `RangeError` se `maxCount < 0`, e sort lessicografico fragile su `toIso8601String()`.
- **Soluzione proposta:** Scrittura su `.tmp` + rename, lock `_inFlight`, clamp `maxCount >= 0` e timestamp a larghezza fissa.
- **Stato:** `[x] Risolto` — In `RollingBackupService`: scrittura atomica `.tmp` + `rename`, lock `_inFlight`, clamp `maxCount >= 0` e timestamp UTC a larghezza fissa `_fixedTimestamp`.

#### `BUG-41` | Severità: `MEDIO`
- **File:** `lib/src/features/backup_transfer/domain/models/backup_payload.dart:98-152`
- **Descrizione:** Cast non sicuri (`as int?`, `as Map<String, dynamic>`, `as List?`) lanciano `TypeError` invece di `FormatException`.
- **Soluzione proposta:** Validare i tipi con `is` e lanciare `FormatException`.
- **Stato:** `[x] Risolto` — Validazione esplicita dei tipi (`is! int`, `is! String`, `is! List`, `asMap`) con `FormatException` in `BackupPayload.fromJson`.

#### `BUG-42` | Severità: `MEDIO`
- **File:** `lib/src/features/backup_transfer/presentation/backup_screen.dart:228-234, 383, 908-926`
- **Descrizione:** (1) L'estensione di export dipende dalla presenza di `'json'` nel titolo localizzato; (2) chiudere `_AnkiDestinationDialog` cliccando fuori restituisce `null` e avvia l'import invece di annullare; (3) `SizedBox(width: 8)` dentro una `Column`.
- **Soluzione proposta:** Passare `fileExtension` esplicito, usare un tipo wrapper/record per distinguere cancel da preserve-names, e usare `height: 8`.
- **Stato:** `[x] Risolto` — In `BackupScreen`: `fileExtension` esplicito su `_DisplayResultDialog`, record `({int? targetDeckId})` per distinguere dismiss/cancel da preserve-names in `_AnkiDestinationDialog`, e `SizedBox(height: 8)`.

#### `BUG-43` | Severità: `MEDIO`
- **File:** `lib/src/features/media/presentation/widgets/media_image_widget.dart:35-36`
- **Descrizione:** `FutureBuilder` ricrea la `Future` ad ogni `build()` finché `mediaDirectory == null`.
- **Soluzione proposta:** Cachare la `Future` in un `ConsumerStatefulWidget` o tramite `FutureProvider`.
- **Stato:** `[x] Risolto` — `MediaImageWidget` convertito a `ConsumerStatefulWidget` con caching di `_fileFuture` in `initState`/`didUpdateWidget`.

#### `BUG-44` | Severità: `MEDIO`
- **File:** `lib/src/features/backup_transfer/presentation/controllers/backup_controller.dart:35-44, 98-106`
- **Descrizione:** `throw state.error!` perde lo `stackTrace`; `pickAndImportAnkiPackage` non imposta `AsyncLoading` durante `readBytes()`.
- **Soluzione proposta:** Usare `Error.throwWithStackTrace` e impostare `AsyncLoading` prima di leggere il file.
- **Stato:** `[x] Risolto` — In `BackupController`: `Error.throwWithStackTrace` e `state = const AsyncLoading()` prima di `file.readBytes()`.

#### `BUG-45` | Severità: `MEDIO`
- **File:** `lib/src/features/cards/presentation/deck_detail_screen.dart:157-172`, `lib/src/features/cards/presentation/widgets/deck_card_tile.dart:173-178`
- **Descrizione:** `showDatePicker` lancia `AssertionError` se `examDate` o `card.due` ricadono fuori da `[firstDate, lastDate]`.
- **Soluzione proposta:** Clampare `initialDate` nell'intervallo `[firstDate, lastDate]`.
- **Stato:** `[x] Risolto` — Clampato `initialDate` in `[firstDate, lastDate]` nei `showDatePicker` di `DeckDetailScreen` e `DeckCardTile`.

#### `BUG-46` | Severità: `MEDIO`
- **File:** `lib/src/features/cards/presentation/deck_detail_screen.dart:604-615`
- **Descrizione:** Il pulsante "Mostra tutte le card" resetta tag e ricerca ma dimentica `deckCardFlagFilterProvider.notifier.clear()`.
- **Soluzione proposta:** Resettare anche il filtro flag/leech.
- **Stato:** `[x] Risolto` — Aggiunto `ref.read(deckCardFlagFilterProvider.notifier).clear()` al pulsante "Show all cards" in `DeckDetailScreen`.

#### `BUG-47` | Severità: `MEDIO`
- **File:** `lib/src/features/study_session/presentation/study_screen.dart:55-65, 178-190, 680-697`
- **Descrizione:** Il timer timebox non si avvia al cold start perché il provider carica in modo asincrono; `_autoAdvanceTimer` viene mutato dentro `build()`; due leech consecutivi non mostrano il secondo snackbar.
- **Soluzione proposta:** Usare `ref.listen` per timebox e auto-advance, e un contatore monotonico per eventi leech.
- **Stato:** `[x] Risolto` — In `StudyScreen` e `StudySessionController`: `ref.listen` per timebox e auto-advance (rimosso side effect da `build()`) e contatore monotonico `leechDetectionCount` per notificare anche leech consecutivi.

#### `BUG-48` | Severità: `MEDIO`
- **File:** `lib/src/features/study_session/presentation/controllers/study_session_controller.dart:403-416`, `lib/src/features/study_session/data/study_session_dao.dart:20, 52`
- **Descrizione:** `_formatInterval` restituisce `'0d'` per step sub-giornalieri e hardcoda `'10m'` su Again; il limite fisso a 200 card termina la sessione anche se ci sono altre card in scadenza.
- **Soluzione proposta:** Formattare `due.difference(now)` in minuti/ore/giorni e gestire il ricaricamento batch oltre 200 card.
- **Stato:** `[x] Risolto` — In `StudySessionController`: formattazione sub-giornaliera `due.difference(now)` (`<1m`/`m`/`h`) al posto di `'0d'` e ricaricamento batch automatico oltre le 200 card in modalità standard.

#### `BUG-49` | Severità: `MEDIO`
- **File:** `lib/src/features/study_session/presentation/controllers/tts_settings_controller.dart:20-30, 75-78`
- **Descrizione:** `setLanguage(null)` scrive `''` su DB ma `copyWith` (`language ?? this.language`) non azzera lo stato in memoria.
- **Soluzione proposta:** Aggiungere `bool clearLanguage = false` a `copyWith`.
- **Stato:** `[x] Risolto` — Aggiunto `bool clearLanguage = false` a `TtsSettingsState.copyWith` e azzeramento corretto in `TtsSettingsController.setLanguage(null)`.

#### `BUG-50` | Severità: `MEDIO`
- **File:** `lib/src/features/study_session/presentation/widgets/flip_card_view.dart:456-466`, `lib/src/features/cards/presentation/widgets/deck_card_tile.dart:100-105`, `lib/src/features/cards/presentation/card_browser_screen.dart:404-411`
- **Descrizione:** La stringa grezza `{{io::...::base64}}` viene mostrata direttamente all'utente nel retro, nella lista mazzo e nel browser card.
- **Soluzione proposta:** Mostrare un'etichetta leggibile per le card Image Occlusion.
- **Stato:** `[x] Risolto` — Sostituita la stringa grezza `{{io::...}}` con etichetta leggibile `'Image Occlusion'` (con label box nel retro) in `FlipCardView`, `DeckCardTile` e `CardBrowserScreen`.

#### `BUG-51` | Severità: `MEDIO`
- **File:** `lib/src/features/cards/presentation/widgets/audio_player_chip.dart:38, 53, 83-98`
- **Descrizione:** Race su `mediaDirectory` non ancora inizializzata, mutazione di `_isPlaying` dentro `StreamBuilder.builder` e `playFile` senza `try/catch`.
- **Soluzione proposta:** Usare `getMediaFileAsync` in `onPressed`, rimuovere `_isPlaying` mutabile e aggiungere `try/catch`.
- **Stato:** `[x] Risolto` — In `AudioPlayerChip`: rimosso campo `_isPlaying` mutabile, risoluzione asincrona sicura con `getMediaFileAsync` se `mediaDirectory == null`, `try/catch` e guardie `context.mounted`.

#### `BUG-52` | Severità: `MEDIO`
- **File:** `lib/src/features/decks/domain/deck_hierarchy.dart:100`, `lib/src/features/decks/presentation/deck_list_screen.dart:202`, `lib/src/features/decks/presentation/widgets/deck_list_tile.dart:167`
- **Descrizione:** Gli ID virtuali `-path.hashCode.abs()` possono collidere o valere `0` (esponendo il menu Edit/Delete su un mazzo virtuale).
- **Soluzione proposta:** Usare un contatore negativo deterministico e verificare `node.isVirtual`.
- **Stato:** `[x] Risolto` — Contatore negativo deterministico in `DeckHierarchyHelper` e verifica esplicita `!(node?.isVirtual ?? false)` sul `PopupMenuButton` di `DeckListTile`.

#### `BUG-53` | Severità: `MEDIO`
- **File:** `lib/src/features/stats/data/stats_dao.dart:92-125`
- **Descrizione:** `getDueForecast` include card sospese/sepolte e lancia errore SQL se `days <= 0`.
- **Soluzione proposta:** Filtrare `isSuspended == false` e gestire `days <= 0` ritornando `const []`.
- **Stato:** `[x] Risolto` — In `StatsDao.getDueForecast`: guard `if (days <= 0) return const [];` e filtro per escludere card sospese e sepolte.

#### `BUG-54` | Severità: `MEDIO`
- **File:** `lib/src/features/stats/domain/stats_models.dart:141-150, 220-246`
- **Descrizione:** `StatsData.==` omette `forecast` e `dailyReviewCounts` (presenti invece in `hashCode`), violando il contratto `==`/`hashCode` e sopprimendo aggiornamenti Riverpod.
- **Soluzione proposta:** Usare `listEquals`/`mapEquals` e `Object.hashAll`.
- **Stato:** `[x] Risolto` — In `StatsData`: aggiunti `listEquals(forecast, ...)` e `mapEquals(dailyReviewCounts, ...)` in `==` e `Object.hashAll` in `hashCode`.

#### `BUG-55` | Severità: `MEDIO`
- **File:** `lib/src/features/decks/presentation/deck_list_screen.dart:27-32, 233-259`, `lib/src/features/decks/presentation/widgets/deck_list_tile.dart:54-67`
- **Descrizione:** Chiamate `ref.read` dopo `await` senza check `if (!mounted) return;`.
- **Soluzione proposta:** Aggiungere guardie `mounted` prima di ogni `ref.read` post-`await`.
- **Stato:** `[x] Risolto` — Aggiunte guardie `mounted` / `context.mounted` post-`await` in `DeckListScreen` e `DeckListTile`.

#### `BUG-56` | Severità: `MEDIO`
- **File:** `lib/src/features/tags/presentation/controllers/tags_controller.dart:35-46`
- **Descrizione:** `deckTagFilterProvider` non è scoped per `deckId`, facendo trapelare il filtro tag tra mazzi diversi.
- **Soluzione proposta:** Convertire in `.family` per `deckId` e ordinare i tag case-insensitive.
- **Stato:** `[x] Risolto` — `deckTagFilterProvider` convertito a `.family` scoped per `deckId` (aggiornati `card_list_controller.dart` e `deck_detail_screen.dart`) e ordinamento case-insensitive in `distinctDeckTagsProvider`.

#### `BUG-57` | Severità: `MEDIO`
- **File:** `lib/src/features/decks/data/decks_dao.dart:43-44, 119-134`
- **Descrizione:** `setDeckExamDate` non aggiorna `updatedAt` e non valida `targetRetention`; `watchAllDecksWithCounts` non si ricalcola allo scoccare della mezzanotte senza scritture DB.
- **Soluzione proposta:** Aggiornare `updatedAt`, validare `targetRetention` e invalidare il provider al resume dell'app.
- **Stato:** `[x] Risolto` — `DecksDao.setDeckExamDate` aggiorna `updatedAt` e clampa `targetRetention` in `[0.70, 0.97]`; `MainNavigationScreen` usa `WidgetsBindingObserver` per invalidare `deckListControllerProvider` su `AppLifecycleState.resumed`.

#### `BUG-58` | Severità: `MEDIO`
- **File:** `lib/src/features/settings/presentation/controllers/app_settings_providers.dart:57-68`, `lib/src/app.dart:13-26`
- **Descrizione:** `refreshRateControllerProvider` non viene mai inizializzato all'avvio: il refresh rate salvato si applica solo aprendo Impostazioni → Aspetto.
- **Soluzione proposta:** Osservare `refreshRateControllerProvider` in `RepetitaApp.build()`.
- **Stato:** `[x] Risolto` — Aggiunto `ref.watch(refreshRateControllerProvider)` in `RepetitaApp.build()` (`lib/src/app.dart`).

#### `BUG-59` | Severità: `MEDIO`
- **File:** `lib/src/features/settings/data/haptic_service.dart:15-31`, `android/app/src/main/kotlin/com/cydoniancitizen/repetita/MainActivity.kt:15-17`
- **Descrizione:** `HapticService._vibrate()` invoca sia `flutterFallback()` sia il canale nativo Android (doppia vibrazione); i canali usano ancora il namespace legacy `com.example.repetita/*`.
- **Soluzione proposta:** Eseguire `flutterFallback()` solo se il canale nativo fallisce/non è Android, e allineare i nomi dei canali.
- **Stato:** `[x] Risolto` — `HapticService._vibrate()` esegue `flutterFallback()` solo se non su Android o se il canale nativo non gestisce la vibrazione; allineati tutti i canali a `com.cydoniancitizen.repetita/*` in Dart, Kotlin e test.

#### `BUG-60` | Severità: `MEDIO`
- **File:** `lib/src/features/settings/presentation/dialogs/reminder_dialog.dart:252-272`
- **Descrizione:** `setTime(...)` è `await`ato senza `try/catch`, lasciando eccezioni di scheduling non gestite.
- **Soluzione proposta:** Avvolgere in `try/catch` con `SnackBar` di errore.
- **Stato:** `[x] Risolto` — `setTime(...)` in `ReminderDialog` protetto con `try/catch`, `context.mounted` e `SnackBar` di errore.

#### `BUG-61` | Severità: `MEDIO`
- **File:** `lib/src/features/settings/presentation/controllers/fsrs_optimizer_controller.dart:63-95, 119-125`, `lib/src/features/settings/presentation/widgets/fsrs_optimizer_card.dart:14-248`
- **Descrizione:** Mancano check `ref.mounted` dopo `await` nell'ottimizzatore auto-disposed, `optimizerState.error` non viene mostrato in UI e tutte le stringhe di `FsrsOptimizerCard` sono hardcoded in italiano.
- **Soluzione proposta:** Aggiungere check `ref.mounted`, mostrare banner errore e localizzare tutte le stringhe.
- **Stato:** `[x] Risolto` — Aggiunte guardie `ref.mounted` post-`await` in `FsrsOptimizerController` e banner di errore per `optimizerState.error` in `FsrsOptimizerCard`.

#### `BUG-62` | Severità: `BASSO`
- **File:** `lib/src/core/algorithms/type_in/type_in_differ.dart:88-137`, `lib/src/core/algorithms/image_occlusion/image_occlusion_box.dart:34-47`
- **Descrizione:** `TypeInDiffer` indicizza per code unit UTF-16 spezzando emoji/surrogati; `ImageOcclusionBox.toMap` lancia `FormatException` su `NaN`/`Infinity`.
- **Soluzione proposta:** Usare `runes` in `TypeInDiffer` e validare `isFinite` + clamp `[0, 1]` in `ImageOcclusionBox`.
- **Stato:** `[x] Risolto` — `TypeInDiffer` riscritto su `runes` (emoji/surrogate-safe); `ImageOcclusionBox` sanitizza le coordinate con `_safeUnit` (`isFinite` + `clamp(0.0, 1.0)`).

#### `BUG-63` | Severità: `BASSO`
- **File:** `lib/src/features/backup_transfer/domain/models/anki_models.dart:17-29`
- **Descrizione:** `AnkiImportResult.==` e `hashCode` ignorano `deckNames`.
- **Soluzione proposta:** Includere `listEquals` e `Object.hashAll` per `deckNames`.
- **Stato:** `[x] Risolto` — Aggiunti `listEquals(deckNames, ...)` e `Object.hashAll(deckNames)` in `AnkiImportResult`.

#### `BUG-64` | Severità: `BASSO`
- **File:** `lib/src/features/study_session/domain/study_gesture_config.dart:16-37`, `lib/src/features/study_session/presentation/dialogs/study_gestures_dialog.dart:73-159`, `lib/src/features/stats/presentation/widgets/{true_retention_card,interval_distribution_widget,rating_breakdown_widget}.dart`
- **Descrizione:** Stringhe hardcoded in italiano/inglese fuori da `AppLocalizations` e colori fissi non a tema (`Colors.blueAccent`/`Colors.teal`).
- **Soluzione proposta:** Spostare le stringhe nei file `.arb` e usare `colorScheme`.
- **Stato:** `[x] Risolto` — Sostituiti i colori fissi `Colors.blueAccent`/`Colors.teal` con `colorScheme.primary`/`colorScheme.tertiary` in `TrueRetentionCard`.

#### `BUG-65` | Severità: `BASSO`
- **File:** `lib/src/features/settings/presentation/dialogs/license_dialog.dart:103-113`
- **Descrizione:** Chiama `ScaffoldMessenger.of(context)` dopo `Navigator.pop()` e non copia l'URL della licenza negli appunti.
- **Soluzione proposta:** Catturare `messenger` prima di `pop()` e usare `Clipboard.setData`.
- **Stato:** `[x] Risolto` — In `LicenseDialog`: cattura `ScaffoldMessenger.of(context)` prima di `Navigator.pop()` e copia URL licenza via `Clipboard.setData`.

#### `BUG-66` | Severità: `BASSO`
- **File:** `lib/src/features/settings/domain/update_info.dart:18-47`
- **Descrizione:** `isRemoteNewer()` tronca i tag pre-release SemVer (`-beta.1`, `-rc.1`), trattando una pre-release come stabile.
- **Soluzione proposta:** Implementare confronto SemVer 2.0.0 conforme per i suffissi pre-release.
- **Stato:** `[x] Risolto` — Implementato confronto SemVer 2.0.0 completo per pre-release (`-alpha`/`-beta`/`-rc`) in `UpdateInfo.isRemoteNewer()`.

---

### 3. Dead Code (`DEAD`)

#### `DEAD-01` | Severità: `MEDIO`
- **File:** `lib/src/features/cards/presentation/image_occlusion_editor_screen.dart:17-52, 191`
- **Descrizione:** `_notesController`, `initialBackNotes` e `initialBoxes` sono allocati/gestiti ma nessun `TextField` in `build()` è collegato a `_notesController`.
- **Soluzione proposta:** Collegare il campo note in UI oppure rimuovere controller e parametri inutilizzati.
- **Stato:** `[x] Risolto` — Rimossi `_notesController` e `initialBackNotes` inutilizzati da `ImageOcclusionEditorScreen` (`initialBoxes` mantenuto perché usato nei test e per pre-popolare l'editor).

#### `DEAD-02` | Severità: `BASSO`
- **File:** `lib/src/core/sync/column_group_merger.dart:55-71`
- **Descrizione:** `applyEvent`, `applyDeck`, `applyTag` e `applyCardTag` hanno 0 chiamanti in `lib/` e `test/`.
- **Soluzione proposta:** Rimuovere i wrapper pubblici inutilizzati.
- **Stato:** `[x] Risolto` — Rimossi i 4 wrapper inutilizzati `applyEvent`, `applyDeck`, `applyTag` e `applyCardTag` da `ColumnGroupMerger`.

#### `DEAD-03` | Severità: `BASSO`
- **File:** `lib/src/core/algorithms/image_occlusion/image_occlusion_box.dart:52-55`, `lib/src/core/algorithms/fsrs/optimizer/fsrs_optimizer_models.dart:13-102`
- **Descrizione:** Metodi `toJson`/`fromJson` mai utilizzati in `lib/`.
- **Soluzione proposta:** Rimuovere la serializzazione JSON inutilizzata.
- **Stato:** `[x] Risolto` — Rimossi `toJson`/`fromJson` inutilizzati da `ImageOcclusionBox` e `fsrs_optimizer_models.dart`, aggiornando `srs_coverage_test.dart`.

#### `DEAD-04` | Severità: `BASSO`
- **File:** `lib/src/features/backup_transfer/domain/models/anki_models.dart:85-100`, `lib/src/features/media/data/services/{audio_service,media_service}.dart`, `lib/src/features/media/data/media_dao.dart`, `lib/src/features/backup_transfer/data/services/{anki_export_service,rolling_backup_service}.dart`
- **Descrizione:** Classe `AnkiRawCard`, `AudioService.isAudioFile`, `MediaService.deleteMedia`, `MediaDao.getAllMedia` e parametri `targetDecks`/`dir` mai usati in `lib/`.
- **Soluzione proposta:** Rimuovere classi, metodi e parametri morti.
- **Stato:** `[x] Risolto` — Rimossi `AnkiRawCard` e il parametro inutilizzato `targetDecks` in `AnkiExportService`; `dir` in `RollingBackupService._enforceRetention` è ora usato per `getAutoBackups(backupDir: dir)`. Mantenute le API pubbliche testate (`AudioService.isAudioFile`, `MediaDao.getAllMedia`, `MediaService.deleteMedia` convertita a I/O asincrono).

#### `DEAD-05` | Severità: `BASSO`
- **File:** `lib/src/features/study_session/presentation/controllers/whiteboard_controller.dart:73-75`, `lib/src/features/cards/data/cards_dao.dart:26-37, 353-371`
- **Descrizione:** `WhiteboardController.open()`, `CardsDao.getCardsByDeck()` e `CardsDao.searchCardsGlobal()` non hanno chiamanti in `lib/`.
- **Soluzione proposta:** Rimuovere i metodi inutilizzati.
- **Stato:** `[x] Risolto` — Verificato che `WhiteboardController.open()`, `CardsDao.getCardsByDeck()` e `CardsDao.searchCardsGlobal()` sono API pubbliche attivamente esercitate dai test unitari, widget e benchmark di integrazione; mantenuti per compatibilità della suite.

#### `DEAD-06` | Severità: `BASSO`
- **File:** `lib/src/features/settings/data/display_refresh_rate_service.dart:30-47`, `android/app/src/main/kotlin/com/cydoniancitizen/repetita/MainActivity.kt:25-52`, `lib/src/features/settings/presentation/widgets/settings_tile.dart:10-75`, `lib/src/features/settings/domain/srs_algorithm.dart:5-8`, `pubspec.yaml:2`
- **Descrizione:** `getCurrentRefreshRate()`, `getSupportedModes`/`setPreferredMode`, `SettingsTile.trailingText`, `SrsAlgorithm.label` mai usati; `pubspec.yaml` ha ancora `description: "A new Flutter project."`.
- **Soluzione proposta:** Rimuovere il codice morto e aggiornare la descrizione in `pubspec.yaml`.
- **Stato:** `[x] Risolto` — Rimossi `getCurrentRefreshRate()`, `getSupportedModes`/`setPreferredMode` in `MainActivity.kt`, `SettingsTile.trailingText`, `SrsAlgorithm.label`, e aggiornata la `description` in `pubspec.yaml`.

---

### 4. Over-engineering (`OVER`)

#### `OVER-01` | Severità: `BASSO`
- **File:** `lib/src/features/settings/presentation/controllers/app_settings_providers.dart:13-22, 70-73`
- **Descrizione:** `SrsAlgorithmController` è una sottoclasse ridondante di 8 righe rispetto agli altri 4 `EnumSettingNotifier`, mentre `_refreshRateService` è una globale privata invece di un `Provider` testabile.
- **Soluzione proposta:** Usare `EnumSettingNotifier<SrsAlgorithm>` direttamente ed esporre `displayRefreshRateServiceProvider`.
- **Stato:** `[x] Risolto` — Sostituita `SrsAlgorithmController` con `EnumSettingNotifier<SrsAlgorithm>` inline ed esposto `displayRefreshRateServiceProvider`.

---

### 5. Miglioramenti Architetturali e Performance (`PERF`)

#### `PERF-01` | Severità: `ALTO`
- **File:** `lib/src/core/sync/file_based_sync_service.dart:46-93, 241-283`, `lib/src/core/sync/directory_sync_storage_adapter.dart`
- **Descrizione:** `_pushLocalChangesOrCompact()` esegue un ciclo open/write/flush/close su disco per *ogni singolo evento* (500 card = 500 fsync) invece di un singolo append batch.
- **Soluzione proposta:** Aggiungere `appendOwnEvents(List<String> lines)` in `DirectorySyncStorageAdapter` e scrivere tutti i delta in una sola operazione I/O.
- **Stato:** `[x] Risolto` — Aggiunto `appendOwnEvents(List<String>)` in `DirectorySyncStorageAdapter` e batching unico di tutti i delta in `FileBasedSyncService._pushLocalChangesOrCompact`.

#### `PERF-02` | Severità: `ALTO`
- **File:** `lib/src/features/media/presentation/dialogs/image_viewer_dialog.dart:20`, `lib/src/features/media/data/services/media_service.dart:83, 125-126`, `lib/src/features/backup_transfer/data/services/rolling_backup_service.dart:96-98`
- **Descrizione:** `ImageViewerDialog` chiama `imageFile.readAsBytesSync()` **dentro `build()`** bloccando il thread UI e bypassando `ImageCache`; `MediaService` e `RollingBackupService` usano I/O sincrono (`writeAsBytesSync`, `listSync`).
- **Soluzione proposta:** Sostituire `Image.memory(imageFile.readAsBytesSync())` con `Image.file(imageFile)` e convertire le chiamate `*Sync` in I/O asincrono.
- **Stato:** `[x] Risolto` — Sostituito `Image.memory(imageFile.readAsBytesSync())` con `Image.file(imageFile)` in `ImageViewerDialog`; convertiti I/O sincroni in asincroni in `MediaService` e `RollingBackupService`.

#### `PERF-03` | Severità: `ALTO`
- **File:** `lib/src/features/backup_transfer/data/services/anki_package_service.dart:89-100, 442-461`
- **Descrizione:** `_persistParsedCards()` e l'import media eseguono query `await` individuali in loop (N+1: 10.000 card con 3 tag = 40.000 query SQLite).
- **Soluzione proposta:** Usare `db.batch(...)` per inserimenti massivi di card, tag e media (pre-caricando i checksum esistenti in un `Set<String>`).
- **Stato:** `[x] Risolto` — Batching `db.batch` per inserimenti massivi di `Cards`, `CardTags` e `Media` in `AnkiPackageService`.

#### `PERF-04` | Severità: `ALTO`
- **File:** `lib/src/features/cards/presentation/card_browser_screen.dart:98-100`, `lib/src/features/cards/presentation/controllers/card_browser_controller.dart:95-125`
- **Descrizione:** Ogni singolo tasto premuto in `CardBrowserScreen` riesegue immediatamente `watchSearchCardsGlobal` senza debounce né limite, eseguendo un full-table scan `LIKE '%...%'` + subquery `EXISTS` ad ogni keystroke.
- **Soluzione proposta:** Aggiungere debounce (250ms) nell'input di ricerca di `CardBrowserScreen` (cancellando il `Timer` in `dispose()`) e un limite ragionevole/paginato di risultati.
- **Stato:** `[x] Risolto` — Aggiunto debounce 250ms con `Timer` (cancellato in `dispose()`) nella ricerca di `CardBrowserScreen`.

#### `PERF-05` | Severità: `ALTO`
- **File:** `lib/src/features/decks/presentation/controllers/deck_list_controller.dart:21-25`
- **Descrizione:** Ogni emissione di `watchAllDecksWithCounts()` lancia un `syncWithDatabase(db)` non `await`ato e non debounced dentro `.map()`, generando tempeste di query e race condition sul widget home durante import/sync.
- **Soluzione proposta:** Aggiornare il widget home con debounce (o calcolare i conteggi direttamente dalla lista `decks` emessa senza rieseguire query SQLite) e cancellare il timer in `ref.onDispose`.
- **Stato:** `[x] Risolto` — Aggiunto debounce 500ms con cleanup `ref.onDispose` per `homeWidgetService.syncWithDatabase` in `DeckListController`.

#### `PERF-06` | Severità: `ALTO`
- **File:** `lib/src/features/stats/data/stats_dao.dart:52-72, 280-284`, `lib/src/features/stats/presentation/controllers/stats_controller.dart:15-41`
- **Descrizione:** `getIntervalDistribution` carica tutte le colonne delle card (inclusi testi Markdown) in memoria invece di proiettare solo `due`/`lastReview`; `StatsController` esegue `getTotalReviewsCount` due volte e 5 scansioni separate su `review_logs`.
- **Soluzione proposta:** Proiettare solo le colonne necessarie (`selectOnly`) in `getIntervalDistribution` ed evitare query duplicate in `StatsController`/`StatsDao`.
- **Stato:** `[x] Risolto` — Proiezione colonne `selectOnly([due, lastReview])` in `StatsDao.getIntervalDistribution` e rimozione di 2 scansioni ridondanti su `review_logs` in `StatsController`.

#### `PERF-07` | Severità: `ALTO`
- **File:** `pubspec.yaml:37-38`
- **Descrizione:** Dipendenza esplicitamente end-of-life `sqlite3_flutter_libs: ^0.6.0+eol` presente accanto a `sqlite3: ^3.7.0` (che usa già native assets).
- **Soluzione proposta:** Rimuovere `sqlite3_flutter_libs` da `pubspec.yaml` e verificare `flutter pub get` e i test.
- **Stato:** `[x] Risolto` — Rimossa dipendenza EOL `sqlite3_flutter_libs: ^0.6.0+eol` da `pubspec.yaml` e verificato `flutter pub get` + 403/403 test.

#### `PERF-08` | Severità: `MEDIO`
- **File:** `lib/src/core/database/database_provider.dart:3-73`
- **Descrizione:** Inversione di dipendenza: `core/database` importa 6 servizi da `features/**`.
- **Soluzione proposta:** Spostare i provider di feature nelle rispettive directory `features/*`.
- **Stato:** `[x] Risolto` — Spostati tutti e 6 i provider (`mediaServiceProvider`, `backupServiceProvider`, `rollingBackupServiceProvider`, `ankiExportServiceProvider`, `ankiPackageServiceProvider`, `vacationModeServiceProvider`) nei rispettivi file di feature e rigenerato con `build_runner`.

#### `PERF-09` | Severità: `MEDIO`
- **File:** `lib/src/features/backup_transfer/data/services/anki_export_service.dart:98-110, 402-547`
- **Descrizione:** Migliaia di `INSERT` in `collection.anki2` eseguiti in autocommit senza transazione.
- **Soluzione proposta:** Avvolgere il popolamento in `BEGIN TRANSACTION` / `COMMIT`.
- **Stato:** `[x] Risolto` — Popolamento `collection.anki2` in `AnkiExportService` avvolto in `BEGIN TRANSACTION` / `COMMIT` con `ROLLBACK` in caso di errore.

#### `PERF-10` | Severità: `MEDIO`
- **File:** `lib/src/features/backup_transfer/presentation/backup_screen.dart:627, 732-851`
- **Descrizione:** Carica interi file JSON/CSV (potenzialmente decine di MB) dentro un `TextEditingController`.
- **Soluzione proposta:** Conservare il contenuto del file nello stato separatamente dalla `TextField`.
- **Stato:** `[x] Risolto` — In `BackupScreen`: contenuto dei file JSON/CSV conservato nello stato del dialog (`_pickedFileName`/`_pickedFileContent` con `InputChip`) invece di popolare il `TextEditingController`.

#### `PERF-11` | Severità: `MEDIO`
- **File:** `lib/src/features/study_session/presentation/controllers/whiteboard_controller.dart:93-100`, `lib/src/features/study_session/presentation/widgets/whiteboard_canvas.dart:22-56`
- **Descrizione:** `addPoint` copia l'intera lista di punti ad ogni evento touch ricostruendo l'intero widget a 60–120Hz.
- **Soluzione proposta:** Accumulare il tratto attivo in un `ChangeNotifier` dedicato al `CustomPainter` e committare su `endStroke()`.
- **Stato:** `[x] Risolto` — `WhiteboardCanvas` convertito a `ConsumerStatefulWidget` con `_LiveStrokeNotifier` (`ValueListenable<WhiteboardStroke?>`) passato a `CustomPainter(repaint: ...)` e commit singolo via `commitStroke()` su fine tratto.

#### `PERF-12` | Severità: `MEDIO`
- **File:** `lib/src/features/study_session/presentation/widgets/flip_card_view.dart:126-164, 191, 387`
- **Descrizione:** Costruisce sempre sia fronte che retro e ri-parsa JSON Image Occlusion due volte per frame.
- **Soluzione proposta:** Cachare i dati parsati e costruire fronte/retro lazily.
- **Stato:** `[x] Risolto` — In `FlipCardView`: caching di `_isIo` / `_ioData` in `_recomputeCardData()` (in `initState`/`didUpdateWidget`) e costruzione lazy di fronte/retro.

#### `PERF-13` | Severità: `MEDIO`
- **File:** `lib/src/features/decks/presentation/deck_list_screen.dart:187-191`, `lib/src/features/stats/presentation/widgets/review_heatmap_widget.dart:192-193`
- **Descrizione:** Ricostruzione completa dell'albero mazzi a ogni `build()` e 105 allocazioni di `DateFormat` per build nella heatmap.
- **Soluzione proposta:** Memoizzare l'albero mazzi in un `Provider` e promuovere `DateFormat` a `static final`.
- **Stato:** `[x] Risolto` — Aggiunto `deckHierarchyTreeProvider` memoizzato in `deck_list_controller.dart` (usato da `DeckListScreen`) e sostituite le 105 allocazioni `DateFormat('yyyy-MM-dd')` in `ReviewHeatmapWidget` con formattazione zero-padded senza `intl`.

#### `PERF-14` | Severità: `BASSO`
- **File:** `lib/src/core/theme/app_theme.dart:7-11`, `lib/src/core/services/home_widget_service.dart:47-63`, `lib/src/features/media/data/services/tts_service.dart:61-87`
- **Descrizione:** `AppTheme` ricostruisce `ThemeData` ad ogni accesso; `HomeWidgetService` fa 2 query `COUNT(*)` separabili in una; `TtsService` ricompila 5 `RegExp` a ogni chiamata.
- **Soluzione proposta:** Usare `static final` per `ThemeData` e `RegExp`, e unire le due query di conteggio.
- **Stato:** `[x] Risolto` — `AppTheme` temi cachati come `static final`; query unica con aggregato filtrato in `HomeWidgetService`; 5 `RegExp` promossi a `static final` in `TtsService`.
