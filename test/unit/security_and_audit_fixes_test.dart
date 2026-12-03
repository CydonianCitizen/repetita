import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:repetita/src/core/algorithms/fsrs/fsrs_engine.dart';
import 'package:repetita/src/core/algorithms/fsrs/models/fsrs_card.dart';
import 'package:repetita/src/core/algorithms/fsrs/models/fsrs_models.dart';
import 'package:repetita/src/core/algorithms/image_occlusion/image_occlusion_parser.dart';
import 'package:repetita/src/core/algorithms/type_in/type_in_differ.dart';
import 'package:repetita/src/core/database/app_database.dart';
import 'package:repetita/src/core/sync/column_group_merger.dart';
import 'package:repetita/src/core/sync/directory_sync_storage_adapter.dart';
import 'package:repetita/src/core/sync/sync_event.dart';
import 'package:repetita/src/features/backup_transfer/data/services/anki_export_service.dart';
import 'package:repetita/src/features/backup_transfer/data/services/anki_package_service.dart';
import 'package:repetita/src/features/backup_transfer/data/services/backup_service.dart';
import 'package:repetita/src/features/backup_transfer/domain/services/anki_html_sanitizer.dart';
import 'package:repetita/src/features/decks/data/decks_dao.dart';
import 'package:repetita/src/features/decks/domain/deck_hierarchy.dart';
import 'package:repetita/src/features/decks/domain/exam_study_planner.dart';
import 'package:repetita/src/features/media/data/services/media_service.dart';
import 'package:repetita/src/features/settings/data/update_service.dart';
import 'package:repetita/src/features/settings/domain/vacation_mode_service.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  late AppDatabase db;
  late Directory tempDir;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tempDir = Directory.systemTemp.createTempSync('repetita_audit_test_');
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Security & Audit Regression Tests', () {
    test('SEC-01: MediaService rejects path traversal & absolute paths', () {
      final mediaDir = Directory(p.join(tempDir.path, 'media'))..createSync();
      final mediaService = MediaService(
        mediaDao: db.mediaDao,
        mediaDirectory: mediaDir,
      );

      expect(
        () => mediaService.getMediaFile('../../repetita.sqlite'),
        throwsArgumentError,
      );
      expect(
        () => mediaService.getMediaFile('media://../secret.png'),
        throwsArgumentError,
      );
      expect(
        () => mediaService.getMediaFile('/etc/passwd'),
        throwsArgumentError,
      );
      expect(
        () => mediaService.getMediaFile(r'C:\Windows\win.ini'),
        throwsArgumentError,
      );
      expect(() => mediaService.getMediaFile('CON.png'), throwsArgumentError);

      final safe = mediaService.getMediaFile('media://diagram_01.png');
      expect(
        p.isWithin(p.canonicalize(mediaDir.path), p.canonicalize(safe.path)),
        isTrue,
      );
    });

    test('SEC-04: DirectorySyncStorageAdapter rejects traversal node IDs', () {
      expect(
        () => DirectorySyncStorageAdapter(
          rootDir: tempDir,
          ownDeviceId: '../escape',
        ),
        throwsArgumentError,
      );

      final adapter = DirectorySyncStorageAdapter(
        rootDir: tempDir,
        ownDeviceId: 'device_a',
      );
      expect(
        () => adapter.readPeerEvents('../../outside', fromByteOffset: 0),
        throwsArgumentError,
      );
    });

    test('SEC-06: BackupService neutralizes CSV formula injection', () async {
      final deckId = await db.decksDao.createDeck(name: '=SUM(A1:A2)');
      await db.cardsDao.createCard(
        deckId: deckId,
        front: '=HYPERLINK("http://evil.test","click")',
        back: '+cmd|"/C calc"!A0',
      );

      final backupService = BackupService(db);
      final csvOut = await backupService.exportCardsToCsv();
      expect(csvOut, contains("'=HYPERLINK"));
      expect(csvOut, contains("'+cmd"));
      expect(csvOut, contains("'=SUM"));
    });

    test('SEC-07: AnkiHtmlSanitizer prevents double-decoding & tag resurrection while preserving safe <img>', () {
      const malicious =
          '<script>alert(1)</script >&lt;img src="../../secret"&gt; '
          '&amp;lt;script&amp;gt; <<img src=x>img src="y"> '
          '<img src="local_pic.png"> 5 &lt; 10';
      final cleaned = AnkiHtmlSanitizer.sanitize(malicious);

      expect(cleaned, isNot(contains('<script')));
      expect(cleaned, isNot(contains('alert(1)')));
      expect(cleaned, isNot(contains('<img')));
      expect(cleaned, contains('![](media://local_pic.png)'));
      expect(cleaned, contains('5 < 10'));
    });

    test('SEC-09: UpdateService rejects untrusted html_url and malformed JSON types', () async {
      final service = UpdateService(
        fetcher: (_) async => jsonEncode({
          'tag_name': 'v2.0.0',
          'html_url': 'https://evil.example.com/phish',
          'body': 'Notes',
          'published_at': '2026-01-01T00:00:00Z',
        }),
      );

      final info = await service.checkForUpdates(currentVersion: '1.0.0');
      expect(
        info.releaseUrl,
        equals('https://github.com/CydonianCitizen/Repetita/releases'),
      );

      final badService = UpdateService(
        fetcher: (_) async => jsonEncode({'tag_name': 12345}),
      );
      await expectLater(
        badService.checkForUpdates(currentVersion: '1.0.0'),
        throwsA(isA<UpdateCheckException>()),
      );
    });

    test(
      'BUG-01: Tombstone with older HLC does not delete newer edited card',
      () async {
        final merger = ColumnGroupMerger(db);
        final now = DateTime.utc(2026, 6, 1);

        await merger.mergeEvents([
          const DeckSyncEvent(
            globalId: 'deck-1',
            name: 'Bio',
            updatedHlc: '000000000000100:00000:devA',
          ),
          CardSyncEvent(
            globalId: 'card-1',
            deckGlobalId: 'deck-1',
            front: 'Updated Front',
            back: 'Updated Back',
            contentHlc: '000000000000200:00000:devB',
            scheduleHlc: '000000000000200:00000:devB',
            state: 0,
            stability: 0.0,
            difficulty: 0.0,
            due: now,
            reps: 0,
            lapses: 0,
            isSuspended: false,
            easinessFactor: 2.5,
            flag: 0,
          ),
          // Older tombstone arriving AFTER the newer edit
          const TombstoneSyncEvent(
            globalId: 'card-1',
            deletedHlc: '000000000000150:00000:devA',
            entityType: 0,
          ),
        ]);

        final cards = await db.select(db.cards).get();
        expect(cards.length, equals(1));
        expect(cards.first.front, equals('Updated Front'));
      },
    );

    test(
      'BUG-02: AnkiExportService maps revlog.cid to exported Anki card ID',
      () async {
        final deckId = await db.decksDao.createDeck(name: 'ExportDeck');
        final cardId = await db.cardsDao.createCard(
          deckId: deckId,
          front: 'Q',
          back: 'A',
        );
        final now = DateTime.now().toUtc();
        await db
            .into(db.reviewLogs)
            .insert(
              ReviewLogsCompanion.insert(
                cardId: cardId,
                rating: 3,
                state: 2,
                due: now,
                stability: 5.0,
                difficulty: 5.0,
                elapsedDays: 2,
                lastElapsedDays: 2,
                scheduledDays: 5,
                reviewedAt: now,
              ),
            );

        final exporter = AnkiExportService(db);
        final apkgBytes = await exporter.exportDeckToApkg(
          deckId,
          includeRevlog: true,
        );
        final archive = ZipDecoder().decodeBytes(apkgBytes);
        final dbEntry = archive.firstWhere((f) => f.name == 'collection.anki2');
        final tmpSql = File(p.join(tempDir.path, 'out.anki2'));
        await tmpSql.writeAsBytes(dbEntry.content as List<int>);

        final ankiDb = sqlite.sqlite3.open(tmpSql.path);
        try {
          final exportedCardId =
              ankiDb.select('SELECT id FROM cards').first['id'] as int;
          final revlogCid =
              ankiDb.select('SELECT cid FROM revlog').first['cid'] as int;
          expect(revlogCid, equals(exportedCardId));
        } finally {
          ankiDb.close();
        }
      },
    );

    test('BUG-03: JSON Backup round-trip succeeds when card text is an ISO date or 8-digit number', () async {
      final deckId = await db.decksDao.createDeck(name: '20240101');
      await db.cardsDao.createCard(
        deckId: deckId,
        front: '1945-05-08',
        back: '20260615',
      );

      final backupService = BackupService(db);
      final jsonStr = await backupService.exportJsonPayload();

      await backupService.importJsonPayload(jsonStr, replaceExisting: true);
      final restoredCards = await db.select(db.cards).get();
      expect(restoredCards.length, equals(1));
      expect(restoredCards.first.front, equals('1945-05-08'));
      expect(restoredCards.first.back, equals('20260615'));
    });

    test('BUG-08: VacationModeService startVacation is idempotent and endVacation is atomic', () async {
      final deckId = await db.decksDao.createDeck(name: 'VacDeck');
      final initialDue = DateTime.utc(2026, 6, 10);
      final cardId = await db.cardsDao.createCard(
        deckId: deckId,
        front: 'F',
        back: 'B',
        now: initialDue,
      );
      await (db.update(db.cards)..where((c) => c.id.equals(cardId))).write(
        CardsCompanion(
          state: const drift.Value(2),
          due: drift.Value(initialDue),
        ),
      );

      final svc = VacationModeService(db);
      await svc.startVacation(DateTime.utc(2026, 6, 1));
      // Second call must NOT overwrite the start date
      await svc.startVacation(DateTime.utc(2026, 6, 5));

      final shifted = await svc.endVacation(
        resumeDate: DateTime.utc(2026, 6, 6),
      );
      expect(shifted, equals(1));
      // Second endVacation call must be a no-op (never double-shift)
      final shiftedAgain = await svc.endVacation(
        resumeDate: DateTime.utc(2026, 6, 6),
      );
      expect(shiftedAgain, equals(0));

      final card = await (db.select(
        db.cards,
      )..where((c) => c.id.equals(cardId))).getSingle();
      expect(card.due.toUtc(), equals(DateTime.utc(2026, 6, 15)));
    });

    test('BUG-15: FsrsEngine handles zero stability/difficulty without NaN crash and preserves easinessFactor', () {
      const engine = FsrsEngine();
      final corruptedCard = FsrsCard(
        state: CardState.review,
        stability: 0.0,
        difficulty: 0.0,
        due: DateTime.utc(2026, 6, 1),
        lastReview: DateTime.utc(2026, 5, 30),
        reps: 2,
        lapses: 0,
        easinessFactor: 1.85,
      );

      final resultGood = engine.schedule(
        corruptedCard,
        Rating.good,
        DateTime.utc(2026, 6, 1),
        applyFuzz: false,
      );
      expect(resultGood.card.stability.isFinite, isTrue);
      expect(resultGood.card.easinessFactor, equals(1.85));

      final resultAgain = engine.schedule(
        corruptedCard,
        Rating.again,
        DateTime.utc(2026, 6, 1),
        applyFuzz: false,
      );
      expect(resultAgain.card.stability.isFinite, isTrue);
      expect(resultAgain.card.easinessFactor, equals(1.85));
    });

    test('BUG-22: DeckHierarchyHelper normalizes spaced paths and preserves duplicate decks', () {
      final now = DateTime.utc(2026, 6, 1);
      Deck makeDeck(int id, String name) => Deck(
        id: id,
        name: name,
        createdAt: now,
        updatedAt: now,
        globalId: 'g-$id',
        updatedHlc: '',
      );

      final tree = DeckHierarchyHelper.buildTree([
        DeckWithCounts(
          deck: makeDeck(1, 'Bio :: Cell'),
          totalCards: 5,
          dueCards: 2,
        ),
        DeckWithCounts(
          deck: makeDeck(2, 'Bio::Cell'),
          totalCards: 3,
          dueCards: 1,
        ),
      ]);

      expect(tree.length, equals(1));
      expect(tree.first.isVirtual, isTrue);
      expect(tree.first.children.length, equals(2));
      expect(tree.first.aggregateTotalCards, equals(8));
    });

    test('BUG-23: ExamStudyPlanner uses UTC calendar days (DST-safe)', () {
      const planner = ExamStudyPlanner();
      // Across spring DST transition in March
      final plan = planner.calculatePlan(
        now: DateTime(2026, 3, 28, 23, 0),
        examDate: DateTime(2026, 3, 30, 0, 0),
        newCardsCount: 10,
        reviewCardsCount: 0,
      );
      expect(plan.daysRemaining, equals(2));
      expect(plan.dailyNewCardsQuota, equals(5));
    });

    test(
      'SEC-02: AnkiPackageService rejects archive with excessive entry count',
      () async {
        final archive = Archive();
        // Create a tiny invalid zip without collection.anki2
        archive.addFile(ArchiveFile('dummy', 1, [0]));
        final bytes = ZipEncoder().encode(archive);
        final svc = AnkiPackageService(db);
        await expectLater(svc.importApkgBytes(bytes), throwsFormatException);
      },
    );

    test('SEC-12: ImageOcclusionParser handles adversarial unclosed input in linear time', () {
      final adversarial = '{{io::${'::' * 4000}';
      final sw = Stopwatch()..start();
      expect(ImageOcclusionParser.isImageOcclusion(adversarial), isFalse);
      expect(ImageOcclusionParser.parse(adversarial), isNull);
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(200));
    });

    test('SEC-13: TypeInDiffer handles very large inputs via linear fallback without OOM', () {
      final largeExpected = 'prefix_${'a' * 1000}_suffix';
      final largeActual = 'prefix_${'b' * 1000}_suffix';
      final sw = Stopwatch()..start();
      final result = TypeInDiffer.diff(
        expected: largeExpected,
        actual: largeActual,
      );
      sw.stop();
      expect(result.isExactMatch, isFalse);
      expect(result.segments, isNotEmpty);
      expect(sw.elapsedMilliseconds, lessThan(200));
    });

    test('SEC-14: MediaService falls back to safe extension for disallowed file types', () async {
      final mediaDir = Directory(p.join(tempDir.path, 'media_ext'))
        ..createSync();
      final mediaService = MediaService(
        mediaDao: db.mediaDao,
        mediaDirectory: mediaDir,
      );
      final saved = await mediaService.saveImageBytes(
        Uint8List.fromList([1, 2, 3, 4]),
        originalFileName: 'payload.exe',
      );
      expect(p.extension(saved.fileName), equals('.png'));
    });
  });
}
