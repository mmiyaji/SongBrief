import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';
import 'package:songbrief/src/settings/snapshot_preferences.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets('overview leads with growth and calendar access at $size', (
      tester,
    ) async {
      await _pump(tester, size: size, hasPrevious: true);
      final calendarLink = find.byKey(const ValueKey('overview-calendar-link'));
      await _reveal(tester, calendarLink);
      expect(find.text('Daily listening records'), findsOneWidget);
      expect(find.text('+8'), findsWidgets);
      expect(find.text('iCloud sync off'), findsNothing);
      await tester.tap(calendarLink);
      await tester.pumpAndSettle();
      final modal = find.byType(BottomSheet);
      expect(modal, findsOneWidget);
      expect(
        find.descendant(of: modal, matching: find.text('Listening calendar')),
        findsOneWidget,
      );
      Navigator.of(tester.element(modal)).pop();
      await tester.pumpAndSettle();
      final disclosure = find.byKey(
        const PageStorageKey('overview-recording-sync-disclosure'),
      );
      await _reveal(tester, disclosure);
      expect(find.text('Recording and sync'), findsWidgets);
      expect(find.text('iCloud sync off'), findsNothing);
      await tester.tap(disclosure);
      await tester.pumpAndSettle();
      expect(find.text('iCloud sync off'), findsOneWidget);
      expect(find.textContaining('Last recorded'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a first snapshot does not invent new plays', (tester) async {
    await _pump(tester, size: const Size(390, 844), hasPrevious: false);
    final calendarLink = find.byKey(const ValueKey('overview-calendar-link'));
    await _reveal(tester, calendarLink);
    final metric = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_SnapshotMetric',
    );
    final newPlays = find.ancestor(
      of: find.text('New plays'),
      matching: metric,
    );
    expect(newPlays, findsOneWidget);
    expect(
      find.descendant(of: newPlays, matching: find.text('—')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: newPlays, matching: find.text('+0')),
      findsNothing,
    );
  });
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      240,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 20,
    );
  }
  await tester.ensureVisible(target.first);
  await tester.pumpAndSettle();
}

Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  required bool hasPrevious,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final now = DateTime.now();
  final previous = DateTime(now.year, now.month, now.day - 1, 12);
  LibraryOverview overview(int count) => LibraryOverview.fromTracks([
    LibraryTrack(
      id: 'fixture-track',
      title: 'Fixture song',
      artist: 'Fixture artist',
      albumTitle: 'Fixture album',
      duration: const Duration(minutes: 4),
      playCount: count,
      skipCount: 1,
      isCloudItem: false,
      lastPlayedAt: now,
    ),
  ], isDemo: false);
  final stats = MusicStatsState(
    authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
    overview: overview(20),
    snapshotHistory: SnapshotHistory(
      snapshots: [
        if (hasPrevious)
          DailyLibrarySnapshot.fromOverview(overview(12), capturedAt: previous),
        DailyLibrarySnapshot.fromOverview(overview(20), capturedAt: now),
      ],
    ),
    snapshotRecordingEnabled: true,
  );
  final container = ProviderContainer(
    overrides: [
      musicDataSharedPreferencesProvider.overrideWithValue(prefs),
      homeSectionProvider.overrideWith(_Overview.new),
      appLanguageProvider.overrideWith(_English.new),
      snapshotCloudSyncProvider.overrideWith(_Local.new),
      musicStatsControllerProvider.overrideWith(() => _Stats(stats)),
      trackArtworkProvider.overrideWith((ref, id) async => null),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const SongBriefApp(),
    ),
  );
  await tester.pumpAndSettle();
}

class _Overview extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.overview;
}

class _English extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}

class _Local extends SnapshotCloudSyncController {
  @override
  bool build() => false;
}

class _Stats extends MusicStatsController {
  _Stats(this.value);
  final MusicStatsState value;
  @override
  Future<MusicStatsState> build() async => value;
}
