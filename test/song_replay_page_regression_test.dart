import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/domain/supplemental_listening_history.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';

const _song = LibraryTrack(
  id: 'replay-pagination',
  title: 'Replay Pagination',
  artist: 'Test Artist',
  albumTitle: 'Test Album',
  appleMusicStoreId: '8491291',
  duration: Duration(minutes: 4),
  playCount: 1000,
  skipCount: 0,
  isCloudItem: false,
);

void main() {
  testWidgets('excluded plays note appears only in affected periods', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(428, 926);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final year = DateTime.now().year - 1;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLanguageProvider.overrideWith(_English.new),
          musicStatsControllerProvider.overrideWith(
            () => _AmbiguousStats(year),
          ),
          playbackControllerProvider.overrideWith(_Playback.new),
          supplementalHistoryProvider.overrideWith(_Ledger.new),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          trackLyricsProvider.overrideWith((ref, id) async => null),
        ],
        child: const SongBriefApp(),
      ),
    );
    await tester.pumpAndSettle();
    final action = find.text('View all').first;
    await tester.scrollUntilVisible(
      action,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(action);
    await tester.pumpAndSettle();
    final page = find.byKey(const ValueKey('song-replay-page'));
    Finder within(Finder match) => find.descendant(of: page, matching: match);
    final note = within(
      find.byKey(const ValueKey('song-replay-unattributed-note')),
    );
    Future<void> tap(Finder control) async {
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    expect(note, findsOneWidget);
    expect(within(find.textContaining('synced counts')), findsNothing);
    await tap(within(find.text('Month')));
    expect(note, findsOneWidget);
    await tap(within(find.byTooltip('Next period')));
    expect(note, findsNothing);
    await tap(within(find.text('All time')));
    expect(note, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'open supplemental sheet and replay drop cleared ledger evidence',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final ledger = _Ledger();
      // Keep both fixture events inside the same civil day even when this
      // test runs near local midnight or on the first day of a new month.
      final now = DateTime.now();
      final time = DateTime(now.year, now.month, now.day - 1, 12);
      final external = LibraryTrack(
        id: 'ledger-only-def',
        title: 'Ledger-only track',
        artist: 'Fixture',
        albumTitle: 'Album',
        appleMusicStoreId: '84920',
        duration: const Duration(minutes: 4),
        playCount: 0,
        skipCount: 0,
        isCloudItem: true,
      );
      final saved = SupplementalListeningHistory.empty().ingest([
        external.copyWith(lastPlayedAt: time),
        external.copyWith(
          lastPlayedAt: time.subtract(const Duration(minutes: 30)),
        ),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(_English.new),
            musicStatsControllerProvider.overrideWith(_Stats.new),
            playbackControllerProvider.overrideWith(_Playback.new),
            supplementalHistoryProvider.overrideWith(() => ledger),
            trackArtworkProvider.overrideWith((ref, id) async => null),
            trackLyricsProvider.overrideWith((ref, id) async => null),
          ],
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      ledger.setHistory(saved);
      await tester.pumpAndSettle();
      final row = find.text(external.title);
      await tester.scrollUntilVisible(
        row,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      final detail = find.byType(BottomSheet).last;
      final playCount = find.descendant(
        of: detail,
        matching: find.text('At least 2'),
      );
      expect(playCount, findsOneWidget);
      await tester.ensureVisible(playCount);
      await tester.tap(playCount);
      await tester.pumpAndSettle();
      final page = find.byKey(const ValueKey('song-replay-page'));
      Finder inPage(Finder target) =>
          find.descendant(of: page, matching: target);
      expect(inPage(find.text(external.title)), findsOneWidget);
      expect(inPage(find.text('2 plays')), findsNWidgets(2));
      ledger.setHistory(
        const SupplementalListeningHistory.empty().clearThrough(DateTime.now()),
      );
      await tester.pumpAndSettle();
      expect(inPage(find.text(external.title)), findsOneWidget);
      expect(inPage(find.text('2 plays')), findsNothing);
      expect(inPage(find.text('1 play')), findsNothing);
      expect(
        inPage(find.text('No dated plays recorded here.')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: detail, matching: find.text('At least 2')),
        findsNothing,
      );
      expect(
        find.descendant(of: detail, matching: find.text('Time unavailable')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('song replay restores older year and bounds dated rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final year = now.year - 2;
    final ledger = _Ledger();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLanguageProvider.overrideWith(_English.new),
          musicStatsControllerProvider.overrideWith(_Stats.new),
          playbackControllerProvider.overrideWith(_Playback.new),
          supplementalHistoryProvider.overrideWith(() => ledger),
        ],
        child: const SongBriefApp(),
      ),
    );
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('song-replay-preview'));
    await tester.scrollUntilVisible(
      preview,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    final viewAll = find.descendant(
      of: preview,
      matching: find.text('View all'),
    );
    await tester.ensureVisible(viewAll);
    await tester.pumpAndSettle();
    await tester.tap(viewAll);
    await tester.pumpAndSettle();

    final page = find.byKey(const ValueKey('song-replay-page'));
    Finder onPage(Finder target) => find.descendant(of: page, matching: target);
    final heading = onPage(
      find.byKey(const ValueKey('song-replay-period-heading')),
    );
    Finder yearHeading(int expected) =>
        find.descendant(of: heading, matching: find.text('$expected'));
    expect(yearHeading(now.year), findsOneWidget);

    ledger.setHistory(
      const SupplementalListeningHistory.empty().ingest([
        for (var i = 0; i < 1000; i++)
          _song.copyWith(lastPlayedAt: DateTime(year, 2, 2, 0, i)),
      ]),
    );
    await tester.pumpAndSettle();
    expect(yearHeading(year), findsOneWidget);
    final pager = onPage(
      find.byKey(const ValueKey('song-replay-record-pager')),
    );
    final rows = onPage(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('song-replay-event-');
      }),
    );
    await tester.ensureVisible(pager);
    await tester.pumpAndSettle();
    expect(onPage(find.text('Page 1 of 42')), findsOneWidget);
    expect(rows, findsNWidgets(24));
    await tester.tap(
      find.descendant(of: pager, matching: find.byTooltip('Next page')),
    );
    await tester.pumpAndSettle();
    expect(onPage(find.text('Page 2 of 42')), findsOneWidget);
    expect(rows, findsNWidgets(24));

    tester.view.physicalSize = const Size(1194, 834);
    await tester.pumpAndSettle();
    expect(onPage(find.text('Page 2 of 42')), findsOneWidget);
    final chart = onPage(find.byKey(const ValueKey('song-replay-chart-pane')));
    final records = onPage(
      find.byKey(const ValueKey('song-replay-record-pane')),
    );
    expect(
      tester.getTopLeft(records).dx,
      greaterThan(tester.getTopRight(chart).dx),
    );

    final nextYear = onPage(find.byTooltip('Next period'));
    final scroll = find
        .descendant(
          of: find.byKey(const ValueKey('song-replay-page-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(nextYear);
    await tester.pumpAndSettle();
    expect(yearHeading(year + 1), findsOneWidget);
    ledger.setHistory(
      const SupplementalListeningHistory.empty().ingest([
        _song.copyWith(lastPlayedAt: DateTime(year, 3, 2)),
        _song.copyWith(lastPlayedAt: DateTime(now.year, 1, 1)),
      ]),
    );
    await tester.pumpAndSettle();
    // Do not move a period deliberately chosen by the listener.
    expect(yearHeading(year + 1), findsOneWidget);

    await tester.tap(nextYear);
    await tester.pumpAndSettle();
    expect(yearHeading(now.year), findsOneWidget);
    if (now.month < 12) {
      final future = onPage(
        find.byKey(ValueKey('song-replay-month-${now.year}-${now.month + 1}')),
      );
      expect(tester.widget<InkWell>(future).onTap, isNull);
    }
    expect(tester.takeException(), isNull);
  });
}

class _English extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}

class _Stats extends MusicStatsController {
  @override
  Future<MusicStatsState> build() async => MusicStatsState(
    authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
    overview: LibraryOverview.fromTracks([_song], isDemo: false),
    snapshotHistory: SnapshotHistory.empty,
  );
}

class _AmbiguousStats extends MusicStatsController {
  _AmbiguousStats(this.year);
  final int year;

  @override
  Future<MusicStatsState> build() async {
    final selected = _song.copyWith(
      playCount: 4,
      lastPlayedAt: DateTime(year, 3, 7),
    );
    final peer = _song.copyWith(id: 'replica', playCount: 3);
    final overview = LibraryOverview.fromTracks([
      selected,
      peer,
    ], isDemo: false);
    return MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: overview,
      snapshotHistory: SnapshotHistory(
        snapshots: [
          DailyLibrarySnapshot.fromOverview(
            LibraryOverview.fromTracks([
              _song.copyWith(playCount: 2),
              peer,
            ], isDemo: false),
            capturedAt: DateTime(year, 3, 1),
            source: 'foreground',
          ),
          DailyLibrarySnapshot.fromOverview(
            overview,
            capturedAt: DateTime(year, 3, 8),
            source: 'foreground',
          ),
        ],
      ),
    );
  }
}

class _Playback extends PlaybackController {
  @override
  PlaybackState build() => const PlaybackState(
    nowPlaying: _song,
    activeTrackId: 'replay-pagination',
    isPlaying: true,
  );
}

class _Ledger extends SupplementalHistoryController {
  @override
  bool get hasRestored => true;
  @override
  SupplementalListeningHistory build() =>
      const SupplementalListeningHistory.empty();
  void setHistory(SupplementalListeningHistory history) => state = history;
}
