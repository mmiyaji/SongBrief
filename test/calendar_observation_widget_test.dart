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
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';

void main() {
  testWidgets('observation minimums appear on observation days and reconcile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final native = _track('native', plays: 4);
    // The title/artist/album match, but the distinct store IDs identify two
    // recordings. The supplemental row must not open the library recording.
    final collision = _track(
      'library-collision',
      title: 'outside song',
      storeId: '111111',
      plays: 23,
    );
    final overview = LibraryOverview.fromTracks([
      native,
      collision,
    ], isDemo: false);
    final history = SnapshotHistory(
      snapshots: [
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([
            native.copyWith(playCount: 3),
            collision,
          ], isDemo: false),
          capturedAt: today
              .subtract(const Duration(days: 1))
              .add(const Duration(hours: 12)),
        ),
        DailyLibrarySnapshot.fromOverview(
          overview,
          capturedAt: today.add(const Duration(hours: 12)),
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        musicDataSharedPreferencesProvider.overrideWithValue(preferences),
        trackArtworkProvider.overrideWith((ref, id) async => null),
        trackLyricsProvider.overrideWith((ref, id) async => null),
        homeSectionProvider.overrideWith(() => _OverviewHomeSection()),
        appLanguageProvider.overrideWith(() => _EnglishLanguage()),
        musicStatsControllerProvider.overrideWith(
          () => _FixedStats(
            MusicStatsState(
              authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
              overview: overview,
              snapshotHistory: history,
              snapshotRecordingEnabled: true,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final outside = _track('outside', storeId: '222222');
    container
        .read(supplementalHistoryProvider.notifier)
        .observe(outside, at: now);
    container.read(supplementalHistoryProvider.notifier).ingest([
      _track('undated'),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SongBriefApp(),
      ),
    );
    await tester.pumpAndSettle();

    // The calendar is a lazy overview panel; reach it before inspecting days.
    final expand = find.byKey(const ValueKey('activity-calendar-expand'));
    await tester.scrollUntilVisible(
      expand,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final todayCell = find
        .byKey(ValueKey('activity-calendar-day-${_dateKey(today)}'))
        .last;
    expect(
      tester.widget<Semantics>(todayCell).properties.label,
      contains('2 plays'),
    );
    expect(
      find.textContaining(
        'Includes at least 1 play with an unknown playback date.',
      ),
      findsWidgets,
    );
    expect(find.textContaining('1 song has no known date'), findsWidgets);

    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Includes at least 1 play with an unknown playback date.',
      ),
      findsWidgets,
    );

    final outsideRow = find.text('outside song - Calendar artist').last;
    await tester.ensureVisible(outsideRow);
    await tester.pumpAndSettle();
    await tester.tap(outsideRow);
    await tester.pumpAndSettle();
    final details = find.byType(BottomSheet).last;
    expect(
      find.descendant(of: details, matching: find.text('At least 1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: details, matching: find.text('23 plays')),
      findsNothing,
    );
    Navigator.of(tester.element(details)).pop();
    await tester.pumpAndSettle();

    // Re-observing the same track later keeps one minimum event.
    container
        .read(supplementalHistoryProvider.notifier)
        .observe(outside, at: now.add(const Duration(days: 1)));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Includes at least 1 play with an unknown playback date.',
      ),
      findsWidgets,
    );

    // A dated event supersedes the observation fallback and shifts its day.
    final datedDay = DateTime(today.year, today.month, today.day - 2);
    container.read(supplementalHistoryProvider.notifier).ingest([
      outside.copyWith(lastPlayedAt: datedDay),
    ]);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Includes at least 1 play with an unknown playback date.',
      ),
      findsNothing,
    );
    // On the first or second day of a month, a dated event from two
    // completed calendar days ago belongs to the previous calendar month.
    // Navigate the actual expanded calendar rather than expecting a day
    // from another month to be rendered in the current one (e.g. Jan 1).
    if (datedDay.year != today.year || datedDay.month != today.month) {
      final previous = find
          .byKey(const ValueKey('activity-calendar-previous-month'))
          .last;
      await tester.ensureVisible(previous);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(previous).onPressed, isNotNull);
      await tester.tap(previous);
      await tester.pumpAndSettle();
    }
    final datedCell = find
        .byKey(ValueKey('activity-calendar-day-${_dateKey(datedDay)}'))
        .last;
    expect(
      tester.widget<Semantics>(datedCell).properties.label,
      contains('1 play'),
    );
    expect(find.textContaining('1 song has no known date'), findsWidgets);
  });
}

LibraryTrack _track(
  String id, {
  int plays = 0,
  DateTime? playedAt,
  String? title,
  String? storeId,
}) => LibraryTrack(
  id: id,
  title: title ?? (id == 'native' ? 'Native song' : '$id song'),
  artist: 'Calendar artist',
  albumTitle: 'Calendar album',
  appleMusicStoreId: storeId,
  playCount: plays,
  skipCount: 0,
  duration: const Duration(minutes: 3),
  isCloudItem: id != 'native',
  lastPlayedAt: playedAt,
);

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class _FixedStats extends MusicStatsController {
  _FixedStats(this.stats);
  final MusicStatsState stats;
  @override
  Future<MusicStatsState> build() async => stats;
}

class _OverviewHomeSection extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.overview;
}

class _EnglishLanguage extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}
