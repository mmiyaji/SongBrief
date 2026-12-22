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
import 'package:songbrief/src/features/home/counted_listening_provider.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';
import 'package:songbrief/src/settings/supplemental_history_preferences.dart';

void main() {
  testWidgets('top gains open songs counted under another device ID', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final playTime = now.subtract(const Duration(minutes: 5));
    LibraryTrack song(String id, String title, int plays) => _track(
      id,
      title == 'Gain one' ? 1 : 2,
      plays: plays,
      title: title,
      playedAt: plays > 10 ? playTime : yesterday,
    );
    // This device owns the 'own-' IDs. The second song was played on the
    // other device and so far only rose under that device's ID.
    final overview = LibraryOverview.fromTracks([
      song('own-1', 'Gain one', 11),
      song('own-2', 'Gain two', 10),
      _track('own-3', 3, title: 'Retained gain', plays: 11, playedAt: playTime),
      _track(
        'different-recording',
        4,
        title: 'Song removed',
        plays: 23,
        playedAt: yesterday,
      ),
    ], isDemo: false);
    final history = SnapshotHistory(
      snapshots: [
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([
            song('own-1', 'Gain one', 10),
            song('other-1', 'Gain one', 10),
            song('own-2', 'Gain two', 10),
            song('other-2', 'Gain two', 10),
            _track(
              'own-3',
              3,
              title: 'Retained gain',
              plays: 10,
              playedAt: yesterday,
            ),
            _track(
              'own-4',
              4,
              title: 'Song removed',
              plays: 10,
              playedAt: yesterday,
            ),
          ], isDemo: false),
          capturedAt: yesterday.add(const Duration(hours: 12)),
        ),
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([
            song('own-1', 'Gain one', 11),
            song('other-1', 'Gain one', 10),
            song('own-2', 'Gain two', 10),
            song('other-2', 'Gain two', 11),
            _track(
              'own-3',
              3,
              title: 'Retained gain',
              plays: 11,
              playedAt: playTime,
            ),
            _track(
              'own-4',
              4,
              title: 'Song removed',
              plays: 11,
              playedAt: playTime,
            ),
          ], isDemo: false),
          capturedAt: now,
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        musicDataSharedPreferencesProvider.overrideWithValue(preferences),
        trackArtworkProvider.overrideWith((ref, id) async => null),
        homeSectionProvider.overrideWith(() => _OverviewHomeSection()),
        appLanguageProvider.overrideWith(() => _EnglishLanguage()),
        musicStatsControllerProvider.overrideWith(
          () => _FixedStats(_stats(overview, history)),
        ),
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

    final heading = find.text('Top gains since previous record');
    await tester.ensureVisible(heading);
    await tester.pumpAndSettle();
    Finder row(String title) => find.descendant(
      of: find.ancestor(of: heading, matching: find.byType(Column)).first,
      matching: find.text(title),
    );
    expect(row('Gain one'), findsOneWidget);
    expect(row('Gain two'), findsOneWidget);
    for (final title in ['Gain one', 'Gain two']) {
      expect(
        find.ancestor(of: row(title), matching: find.byType(InkWell)),
        findsWidgets,
        reason: '$title should open its library track',
      );
    }
    expect(
      tester.getTopLeft(row('Gain one')).dx,
      tester.getTopLeft(row('Gain two')).dx,
    );
    expect(row('Song removed'), findsNothing);
    final seeAll = find.text('See all 4 songs').first;
    await tester.ensureVisible(seeAll);
    await tester.pumpAndSettle();
    await tester.tap(seeAll);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final removed = find.descendant(
      of: sheet,
      matching: find.text('Song removed'),
    );
    await tester.tap(removed);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet.last, matching: find.text('Recorded plays')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet.last, matching: find.text('Activity album')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet.last, matching: find.text('23 plays')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('trend does not count or flag a late mirrored update', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final playTime = yesterday.add(const Duration(hours: 10));
    final older = yesterday.subtract(const Duration(days: 2));
    final lead = _track('device-a', 42, plays: 11, playedAt: playTime);
    final lagBefore = _track('device-b', 42, plays: 10, playedAt: older);
    final lagAfter = _track('device-b', 42, plays: 11, playedAt: playTime);
    final overview = LibraryOverview.fromTracks([
      lead,
      lagAfter,
    ], isDemo: false);
    final history = SnapshotHistory(
      snapshots: [
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([lead, lagBefore], isDemo: false),
          capturedAt: yesterday.add(const Duration(hours: 12)),
        ),
        DailyLibrarySnapshot.fromOverview(overview, capturedAt: now),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        musicDataSharedPreferencesProvider.overrideWithValue(preferences),
        trackArtworkProvider.overrideWith((ref, id) async => null),
        homeSectionProvider.overrideWith(() => _OverviewHomeSection()),
        appLanguageProvider.overrideWith(() => _EnglishLanguage()),
        musicStatsControllerProvider.overrideWith(
          () => _FixedStats(_stats(overview, history)),
        ),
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
    expect(find.text('+1*'), findsNothing);
    expect(find.text('Some plays may be counted twice.'), findsNothing);
  });
  testWidgets('relocation of a mirrored play shows no duplicate notice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final playTime = yesterday.add(const Duration(hours: 10));
    final lead = _track('device-a', 42, plays: 11, playedAt: playTime);
    final lagBefore = _track(
      'device-b',
      42,
      plays: 10,
      playedAt: yesterday.subtract(const Duration(days: 2)),
    );
    final lagAfter = _track('device-b', 42, plays: 11, playedAt: playTime);
    final overview = LibraryOverview.fromTracks([
      lead,
      lagAfter,
    ], isDemo: false);
    final history = SnapshotHistory(
      snapshots: [
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([lead, lagBefore], isDemo: false),
          capturedAt: yesterday.add(const Duration(hours: 12)),
        ),
        DailyLibrarySnapshot.fromOverview(overview, capturedAt: now),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        musicDataSharedPreferencesProvider.overrideWithValue(preferences),
        trackArtworkProvider.overrideWith((ref, id) async => null),
        homeSectionProvider.overrideWith(() => _OverviewHomeSection()),
        appLanguageProvider.overrideWith(() => _EnglishLanguage()),
        musicStatsControllerProvider.overrideWith(
          () => _FixedStats(_stats(overview, history)),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(supplementalHistoryProvider.notifier).ingest([
      _track(
        'device-b',
        42,
        plays: 1,
        playedAt: yesterday.add(const Duration(hours: 23, minutes: 55)),
      ),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SongBriefApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Some plays may be counted twice.'), findsNothing);
    expect(find.text('+1*'), findsNothing);
    expect(find.text('+0*'), findsNothing);
  });

  testWidgets(
    'trend assigns a confirmed cross-midnight play to its actual day',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final track = _track('native-42', 42, plays: 9);
      final overview = LibraryOverview.fromTracks([track], isDemo: false);
      final history = SnapshotHistory(
        snapshots: [
          DailyLibrarySnapshot.fromOverview(
            LibraryOverview.fromTracks([
              track.copyWith(playCount: 8),
            ], isDemo: false),
            capturedAt: yesterday.add(const Duration(hours: 12)),
          ),
          DailyLibrarySnapshot.fromOverview(overview, capturedAt: now),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          musicDataSharedPreferencesProvider.overrideWithValue(preferences),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          homeSectionProvider.overrideWith(() => _OverviewHomeSection()),
          appLanguageProvider.overrideWith(() => _EnglishLanguage()),
          musicStatsControllerProvider.overrideWith(
            () => _FixedStats(_stats(overview, history)),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(supplementalHistoryProvider.notifier).ingest([
        _track(
          'history-row',
          42,
          plays: 1,
          playedAt: yesterday.add(const Duration(hours: 23, minutes: 55)),
        ),
      ]);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      final yesterdayLabel = '${yesterday.month}/${yesterday.day}';
      final todayLabel = '${today.month}/${today.day}';
      expect(
        find.descendant(
          of: find.byKey(ValueKey('snapshot-trend-$yesterdayLabel')),
          matching: find.text('+1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey('snapshot-trend-$todayLabel')),
          matching: find.text('+0'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'native-match supplemental event stays additive until caught up',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final date = DateTime.now();
      final today = DateTime(date.year, date.month, date.day);
      final now = DateTime(date.year, date.month, date.day, 12);
      final native = _track('native-42', 42, plays: 8);
      final overview = LibraryOverview.fromTracks([native], isDemo: false);
      final history = _history(native, 8, today, now);
      final controller = _FixedStats(_stats(overview, SnapshotHistory.empty));
      final container = ProviderContainer(
        overrides: [
          musicDataSharedPreferencesProvider.overrideWithValue(preferences),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          homeSectionProvider.overrideWith(() => _OverviewHomeSection()),
          appLanguageProvider.overrideWith(() => _EnglishLanguage()),
          musicStatsControllerProvider.overrideWith(() => controller),
        ],
      );
      addTearDown(container.dispose);
      final eventAt = now.subtract(const Duration(minutes: 5));
      container.read(supplementalHistoryProvider.notifier).ingest([
        _track('history-row', 42, plays: 1, playedAt: eventAt),
      ]);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      await _expectActivityShown(tester, today);

      // Persisted dated history works before the first native snapshot exists.
      controller.publish(_stats(overview, history));
      await tester.pumpAndSettle();
      await _expectActivityShown(tester, today);

      await container
          .read(supplementalHistoryIncludedProvider.notifier)
          .setEnabled(false);
      expect(container.read(supplementalHistoryIncludedProvider), isFalse);
      expect(container.read(countedSupplementalEventsProvider), isEmpty);
      await tester.pumpAndSettle();
      final disabledDay = find
          .byKey(ValueKey('activity-calendar-day-${_dateKey(today)}'))
          .last;
      expect(
        tester.widget<Semantics>(disabledDay).properties.label,
        isNot(contains('1 play')),
      );
      await container
          .read(supplementalHistoryIncludedProvider.notifier)
          .setEnabled(true);
      await tester.pumpAndSettle();
      await _expectActivityShown(tester, today);

      // A later native snapshot catches up by one, consuming the same event.
      final caughtUpOverview = LibraryOverview.fromTracks([
        native.copyWith(playCount: 9),
      ], isDemo: false);
      controller.publish(
        _stats(
          caughtUpOverview,
          SnapshotHistory(
            snapshots: [
              ...history.snapshots.take(1),
              DailyLibrarySnapshot.fromOverview(
                caughtUpOverview,
                capturedAt: now.add(const Duration(hours: 1)),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _expectActivityShown(tester, today);

      // Stable rebuilds do not count the ledger event twice.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      await _expectActivityShown(tester, today);
    },
  );
}

Future<void> _expectActivityShown(WidgetTester tester, DateTime day) async {
  final dayCell = find
      .byKey(ValueKey('activity-calendar-day-${_dateKey(day)}'))
      .last;
  expect(
    tester.widget<Semantics>(dayCell).properties.label,
    contains('1 play'),
  );
  expect(
    find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey &&
          (widget.key! as ValueKey).value.toString().startsWith(
            'snapshot-trend-',
          ),
    ),
    findsOneWidget,
  );
}

MusicStatsState _stats(LibraryOverview overview, SnapshotHistory history) =>
    MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: overview,
      snapshotHistory: history,
      snapshotRecordingEnabled: true,
    );

SnapshotHistory _history(
  LibraryTrack track,
  int plays,
  DateTime today,
  DateTime now,
) => SnapshotHistory(
  snapshots: [
    DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks([
        track.copyWith(playCount: plays),
      ], isDemo: false),
      capturedAt: today
          .subtract(const Duration(days: 1))
          .add(const Duration(hours: 12)),
    ),
    DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks([
        track.copyWith(playCount: plays),
      ], isDemo: false),
      capturedAt: now.subtract(const Duration(minutes: 10)),
    ),
  ],
);

LibraryTrack _track(
  String id,
  int catalogId, {
  required int plays,
  DateTime? playedAt,
  String title = 'Native song',
}) => LibraryTrack(
  id: id,
  title: title,
  artist: 'Activity artist',
  albumTitle: 'Activity album',
  appleMusicStoreId: catalogId.toString(),
  playCount: plays,
  skipCount: 0,
  duration: const Duration(minutes: 3),
  isCloudItem: false,
  lastPlayedAt: playedAt,
);

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class _FixedStats extends MusicStatsController {
  _FixedStats(this._value);
  final MusicStatsState _value;
  @override
  Future<MusicStatsState> build() async => _value;
  void publish(MusicStatsState value) => state = AsyncData(value);
}

class _OverviewHomeSection extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.overview;
}

class _EnglishLanguage extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}
