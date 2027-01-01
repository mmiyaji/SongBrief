part of '../home_screen.dart';

// Stable across display-only copies of the current player item.
typedef _ReplayIdentity = (
  String,
  String?,
  String,
  String,
  String,
  DateTime?,
  bool,
);

typedef _ReplayAliasIdentity = (String, String?);

_ReplayAliasIdentity? _replayAliasIdentity(LibraryTrack? alias) => alias == null
    ? null
    : (alias.id, validAppleMusicCatalogId(alias.appleMusicStoreId));

class _ReplaySelection {
  _ReplaySelection(this.track);

  final LibraryTrack track;
  late final _ReplayIdentity identity = (
    track.id,
    validAppleMusicCatalogId(track.appleMusicStoreId),
    track.title,
    track.artist,
    track.albumTitle,
    track.lastPlayedAt,
    track.lastPlayedAtIsObservation,
  );

  @override
  bool operator ==(Object other) =>
      other is _ReplaySelection && other.identity == identity;
  @override
  int get hashCode => identity.hashCode;
}

final _replayCatalogCopies = Expando<Map<String, Set<String>>>(
  'replayCatalogCopies',
);

const _emptyReplayHistory = SongReplayHistory([], [], []);

// Wait through a rendered frame, not a timer that can outlive the route.
class _ReplayFrameWorker {
  int? _frame;
  Completer<void>? _waiting;
  bool _closed = false;

  Future<void> yieldWork() {
    if (_closed) return Future<void>.value();
    final active = _waiting;
    if (active != null) return active.future;
    final waiting = _waiting = Completer<void>();
    final binding = WidgetsBinding.instance;
    _frame = binding.scheduleFrameCallback((_) {
      _frame = null;
      binding.addPostFrameCallback((_) {
        if (_waiting != waiting) return;
        _waiting = null;
        waiting.complete();
      });
    });
    return waiting.future;
  }

  void close() {
    _closed = true;
    final frame = _frame;
    if (frame != null) WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    _frame = null;
    final active = _waiting;
    _waiting = null;
    active?.complete();
  }
}

class _SongReplayProjectionCache {
  _SongReplayProjectionCache(
    this.overview,
    this.history,
    this.ledger,
    this.authorised,
  );

  final LibraryOverview? overview;
  final SnapshotHistory history;
  final SupplementalListeningHistory? ledger;
  final bool authorised;
  final _recent =
      <(_ReplayIdentity, _ReplayAliasIdentity?), SongReplayHistory>{};
  final _verifiedDuringRefresh =
      <(_ReplayIdentity, SongReplayHistory), SongReplayHistory?>{};
  Future<void>? _sourcePreparation;
  bool _current = true;
  _ReplayFrameWorker? _sourceWork;
  int _sourceUsers = 0;

  void Function() retainSource() {
    _sourceUsers++;
    var retained = true;
    return () {
      if (!retained) return;
      retained = false;
      if (--_sourceUsers == 0) {
        _sourceWork?.close();
        _sourceWork = null;
        _sourcePreparation = null;
      }
    };
  }

  void dispose() {
    _current = false;
    _sourceWork?.close();
  }

  SongReplayHistory? ready((_ReplayIdentity, _ReplayAliasIdentity?) key) {
    final result = _recent.remove(key);
    if (result != null) _recent[key] = result;
    return result;
  }

  bool retainsAuthorisedEvidenceFrom(_SongReplayProjectionCache old) {
    if (identical(old, this)) return true;
    if (!authorised ||
        !old.authorised ||
        !identical(overview, old.overview) ||
        !identical(ledger, old.ledger)) {
      return false;
    }
    // A purge, a filter change, or a library/account change must drop the
    // previous result; an append that preserves every previous snapshot may
    // keep its dated data visible during the short refresh.
    final previous = old.history.snapshots;
    final current = history.snapshots;
    if (current.length < previous.length) return false;
    for (var i = 0; i < previous.length; i++) {
      if (!identical(current[i], previous[i])) return false;
    }
    return true;
  }

  SongReplayHistory? retainVerifiedDates(
    _ReplaySelection selection,
    SongReplayHistory previous,
    _SongReplayProjectionCache old,
  ) {
    if (!authorised || !old.authorised || previous.exact.isEmpty) return null;
    final currentRow = overview?.trackById(selection.track.id);
    final oldRow = old.overview?.trackById(selection.track.id);
    final sameStoredLedger =
        identical(ledger, old.ledger) &&
        (currentRow == null) == (oldRow == null);
    if (currentRow == null && !sameStoredLedger) return null;
    if (currentRow != null &&
        (oldRow == null ||
            !matchesSongReplayIdentity(oldRow, currentRow) ||
            !sameHistoryTrack(oldRow, currentRow))) {
      return null;
    }
    final previousLatest = old.history.snapshots.lastOrNull;
    final currentLatest = history.snapshots.lastOrNull;
    // A destructive reset or filter change is not a benign refresh. Dates
    // that aren't independently present in the new authorised data are
    // never retained, regardless of how similar the old source looked.
    if (old.history.snapshots.length > history.snapshots.length ||
        previousLatest != null &&
            (currentLatest == null ||
                !previousLatest.hasCompatibleFilterProfileWith(
                  currentLatest,
                ))) {
      return null;
    }
    final key = (selection.identity, previous);
    if (_verifiedDuringRefresh.length >= 24 &&
        !_verifiedDuringRefresh.containsKey(key)) {
      _verifiedDuringRefresh.remove(_verifiedDuringRefresh.keys.first);
    }
    return _verifiedDuringRefresh.putIfAbsent(key, () {
      final priorDates = previous.exact
          .map((event) => event.playedAt.microsecondsSinceEpoch)
          .toSet();
      final verified = <int>{
        if (sameStoredLedger) ...previous.ledgerExactDates,
        if (currentRow != null)
          ...verifiedNativeReplayDates(currentRow, history, priorDates),
      };
      if (verified.isEmpty) return null;
      return SongReplayHistory(
        previous.exact
            .where(
              (event) =>
                  verified.contains(event.playedAt.microsecondsSinceEpoch),
            )
            .toList(growable: false),
        const [],
        const [],
      );
    });
  }

  Future<void> _prepareSources(_ReplayFrameWorker worker) async {
    bool needed() => _current && identical(worker, _sourceWork);
    final library = overview;
    if (library != null &&
        !library.isDemo &&
        _replayCatalogCopies[library] == null) {
      final index = <String, Set<String>>{};
      final budget = Stopwatch()..start();
      var visited = 0;
      for (final track in library.tracks) {
        final id = validAppleMusicCatalogId(track.appleMusicStoreId);
        if (id != null) (index[id] ??= <String>{}).add(track.id);
        if ((++visited & 127) == 0 && budget.elapsedMicroseconds >= 4000) {
          await worker.yieldWork();
          if (!needed()) return;
          budget.reset();
        }
      }
      _replayCatalogCopies[library] ??= index;
    }
    if (!needed() || library?.isDemo == true) return;
    await prepareLegacyReplayCounters(
      history,
      isCurrent: needed,
      yieldWork: worker.yieldWork,
    );
  }

  Future<SongReplayHistory> load(
    _ReplaySelection selection,
    LibraryTrack? alias,
    bool Function() requested,
    Future<void> Function() yieldWork,
  ) async {
    bool isCurrent() => _current && requested();
    if (!isCurrent()) return _emptyReplayHistory;
    final key = (selection.identity, _replayAliasIdentity(alias));
    final warm = ready(key);
    if (warm != null) return warm;
    await (_sourcePreparation ??= _prepareSources(
      _sourceWork ??= _ReplayFrameWorker(),
    ));
    if (!isCurrent()) return _emptyReplayHistory;

    final library = overview;
    final catalogId = selection.identity.$2;
    final copies = library == null || library.isDemo || catalogId == null
        ? const <String>{}
        : _replayCatalogCopies[library]?[catalogId] ?? const <String>{};
    final events = library?.isDemo == true || ledger == null
        ? const <SupplementalListeningEvent>[]
        : await ledger!.replayEventsMatching(
            (candidate) => matchesResolvedSongReplayIdentity(
              selection.track,
              candidate,
              alias,
            ),
            isCurrent: isCurrent,
            yieldWork: yieldWork,
          );
    if (!isCurrent()) return _emptyReplayHistory;
    final nativeHistory = library?.isDemo == true
        ? SnapshotHistory.empty
        : history;
    final prepared = await prepareAmbiguousReplayWindows(
      nativeHistory,
      selection.track.id,
      isCurrent: isCurrent,
      yieldWork: yieldWork,
    );
    if (!isCurrent()) return _emptyReplayHistory;
    final projection = projectSongReplayHistory(
      track: selection.track,
      history: nativeHistory,
      events: events,
      inLibraryCopies: copies,
      preparedNative: prepared,
      resolvedAlias: alias,
    );
    if (_recent.length >= 24) _recent.remove(_recent.keys.first);
    _recent[key] = projection;
    return projection;
  }
}

final _replayProjectionCacheProvider = Provider<_SongReplayProjectionCache>((
  ref,
) {
  final source = ref.watch(
    musicStatsControllerProvider.select(
      (state) => (
        state.value?.overview,
        state.value?.snapshotHistory,
        state.value?.authorizationStatus.canReadLibrary == true,
      ),
    ),
  );
  final ledger = ref.watch(supplementalHistoryIncludedProvider)
      ? ref.watch(supplementalHistoryProvider)
      : null;
  final cache = _SongReplayProjectionCache(
    source.$1,
    source.$2 ?? SnapshotHistory.empty,
    ledger,
    source.$3,
  );
  ref.onDispose(cache.dispose);
  return cache;
});

typedef _ReplayHistoryResult = (
  SongReplayHistory,
  _SongReplayProjectionCache,
  _ReplayAliasIdentity?,
);

LibraryTrack? _currentOutsideReplayEvidence(WidgetRef ref, LibraryTrack track) {
  if (!ref.watch(supplementalHistoryIncludedProvider)) return null;
  // The route may have opened from a recent row, Rankings, or Library.
  // Resolve against their current scoped data rather than a frozen row.
  return _outsidePlaybackHistoryMatch(
        track,
        ref.watch(visibleOutsideLibraryPlaysProvider),
      ) ??
      _outsidePlaybackHistoryMatch(
        track,
        ref.watch(countedOutsideTracksProvider),
      ) ??
      _outsidePlaybackHistoryMatch(
        track,
        ref.watch(librarySupplementalTracksProvider),
      );
}

final _outsideReplayAliasProvider = Provider.autoDispose
    .family<LibraryTrack?, _ReplaySelection>((ref, selection) {
      final overview = ref.watch(
        musicStatsControllerProvider.select((state) => state.value?.overview),
      );
      if (overview?.isDemo == true ||
          overview?.trackById(selection.track.id) != null) {
        return null;
      }
      if (!ref.watch(supplementalHistoryIncludedProvider)) return null;
      final displayed = _outsidePlaybackHistoryMatch(
        selection.track,
        ref.watch(visibleOutsideLibraryPlaysProvider),
      );
      final ledgerRow = ref
          .watch(outsideHistoryCounterCatalogProvider)
          .matchSupplementalHistoryTrack(displayed ?? selection.track);
      return ledgerRow ??
          (displayed?.id == selection.track.id ? null : displayed);
    });

final _songReplayHistoryProvider = FutureProvider.autoDispose
    .family<_ReplayHistoryResult, _ReplaySelection>((ref, selection) {
      final cache = ref.watch(_replayProjectionCacheProvider);
      final alias = ref.watch(_outsideReplayAliasProvider(selection));
      _ReplayHistoryResult result(SongReplayHistory history) =>
          (history, cache, _replayAliasIdentity(alias));
      final ready = cache.ready((
        selection.identity,
        _replayAliasIdentity(alias),
      ));
      if (ready != null) return result(ready);
      // The keyed provider deduplicates the chart and last-played consumers.
      final work = _ReplayFrameWorker();
      ref.onDispose(work.close);
      final paint = WidgetsBinding.instance.endOfFrame;
      return paint.then((_) async {
        if (!ref.mounted) return result(_emptyReplayHistory);
        await work.yieldWork();
        if (!ref.mounted) return result(_emptyReplayHistory);
        final releaseSource = cache.retainSource();
        final removeDispose = ref.onDispose(releaseSource);
        try {
          return result(
            await cache.load(
              selection,
              alias,
              () => ref.mounted,
              work.yieldWork,
            ),
          );
        } finally {
          removeDispose();
          releaseSource();
        }
      });
    });

SongReplayHistory? _usableSongReplay(
  WidgetRef ref,
  _ReplaySelection selection,
  AsyncValue<_ReplayHistoryResult> replay,
) {
  final result = replay.value;
  if (result == null) return null;
  final cache = ref.watch(_replayProjectionCacheProvider);
  final alias = ref.watch(_outsideReplayAliasProvider(selection));
  if (result.$3 != _replayAliasIdentity(alias)) return null;
  if (cache.retainsAuthorisedEvidenceFrom(result.$2)) return result.$1;
  return replay.isLoading
      ? cache.retainVerifiedDates(selection, result.$1, result.$2)
      : null;
}

final _replayLedgerRestoredProvider = FutureProvider.autoDispose<void>((ref) {
  return ref.watch(supplementalHistoryProvider.notifier).restored;
});

bool _replayHistoryPending(WidgetRef ref) {
  final booting = ref.watch(
    musicStatsControllerProvider.select(
      (state) => state.isLoading && !state.hasValue,
    ),
  );
  if (booting) return true;
  if (!ref.watch(supplementalHistoryIncludedProvider)) return false;
  final ledger = ref.watch(supplementalHistoryProvider.notifier);
  return !ledger.hasRestored &&
      ref.watch(_replayLedgerRestoredProvider).isLoading;
}

String _replayLoadingLabel(BuildContext context) => _t(
  context,
  'Loading play history…',
  '再生履歴を読み込み中…',
  zh: '正在加载播放历史…',
  ko: '재생 기록 불러오는 중…',
);

// A route owns its selected identity, not a frozen copy of the evidence.
// History removal/opt-out must invalidate the date and count on open routes.
LibraryTrack _currentSelectedReplayTrack(
  WidgetRef ref,
  LibraryTrack selected,
  LibraryOverview? overview,
) {
  final native = overview?.trackById(selected.id);
  if (native != null && matchesSongReplayIdentity(selected, native)) {
    return native;
  }
  final player = ref.watch(
    playbackControllerProvider.select((playback) => playback.nowPlaying),
  );
  final active = player != null && matchesSongReplayIdentity(selected, player)
      ? player
      : null;
  final currentHistory = _currentOutsideReplayEvidence(ref, selected);
  final ledger = currentHistory == null
      ? null
      : ref
            .watch(outsideHistoryCounterCatalogProvider)
            .matchSupplementalHistoryTrack(currentHistory);
  final shelf = ledger ?? currentHistory;
  final dateSource = active?.lastPlayedAt != null ? active : shelf;
  return selected.copyWith(
    playCount: math.max(active?.playCount ?? 0, currentHistory?.playCount ?? 0),
    skipCount: active?.skipCount ?? 0,
    clearLastPlayedAt: dateSource?.lastPlayedAt == null,
    lastPlayedAt: dateSource?.lastPlayedAt,
    lastPlayedAtIsObservation: dateSource?.lastPlayedAtIsObservation ?? false,
  );
}

String _replayNotRecorded(BuildContext context) =>
    _t(context, 'Not recorded', '記録なし', zh: '无记录', ko: '기록 없음');

String _replayDateLabel(
  BuildContext context,
  WidgetRef ref,
  LibraryTrack track, {
  required bool compact,
}) {
  final demo = ref.watch(
    musicStatsControllerProvider.select(
      (state) => state.value?.overview.isDemo,
    ),
  );
  final selection = _ReplaySelection(track);
  final replay = demo == true
      ? null
      : ref.watch(_songReplayHistoryProvider(selection));
  final date = demo == true
      ? track.lastPlayedAt
      : replay == null
      ? null
      : _usableSongReplay(ref, selection, replay)?.exact.lastOrNull?.playedAt;
  if (date == null && demo != true) {
    if (replay?.isLoading == true || _replayHistoryPending(ref)) {
      return _t(context, 'Loading…', '読み込み中…', zh: '加载中…', ko: '불러오는 중…');
    }
    return _t(
      context,
      'Date not recorded',
      '日時の記録なし',
      zh: '未记录日期',
      ko: '날짜 기록 없음',
    );
  }
  return compact
      ? _shortPlayedAtLabel(context, date)
      : date == null
      ? _playedAtLabel(context, null)
      : _playedAtLabel(context, date.toLocal());
}

class _SongReplayPreview extends ConsumerWidget {
  const _SongReplayPreview({
    required this.track,
    this.historyPending = false,
    this.inNowPlaying = false,
  });

  final LibraryTrack track;
  final bool historyPending;
  final bool inNowPlaying;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = _ReplaySelection(track);
    final replay = ref.watch(_songReplayHistoryProvider(selection));
    final history =
        _usableSongReplay(ref, selection, replay) ?? _emptyReplayHistory;
    final pending =
        historyPending || replay.isLoading || _replayHistoryPending(ref);
    final now = DateTime.now();
    final months = List.generate(12, (index) {
      final month = DateTime(now.year, now.month - 11 + index);
      final end = DateTime(month.year, month.month + 1);
      final count = history.countFor(month, end);
      return (month, pending && count == 0 ? null : count);
    });
    final recorded = months.any((bin) => bin.$2 != null);
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final maxCount = months.fold<int>(
      1,
      (max, bin) => math.max(max, bin.$2 ?? 0),
    );
    final title = inNowPlaying
        ? _t(
            context,
            'This song’s play history',
            'この曲の再生履歴',
            zh: '这首歌的播放历史',
            ko: '이 곡의 재생 기록',
          )
        : _t(context, 'Play history', '再生履歴', zh: '播放历史', ko: '재생 기록');
    final subtitle = _t(
      context,
      'Dated plays · Last 12 months',
      '日時が確認できた再生 · 過去12か月',
      zh: '有日期的播放 · 最近12个月',
      ko: '날짜가 확인된 재생 · 최근 12개월',
    );
    final unavailable = _t(
      context,
      'No dated plays recorded',
      '日時つきの再生記録はまだありません',
      zh: '暂无带日期的播放记录',
      ko: '날짜가 있는 재생 기록이 없습니다',
    );
    final locale = _localeName(context);
    final monthLabels = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final month in [months.first.$1, months[5].$1, months.last.$1])
          Text(
            DateFormat.MMM(locale).format(month),
            style: theme.textTheme.labelSmall,
          ),
      ],
    );
    final heading = LayoutBuilder(
      builder: (context, bounds) {
        final stacked =
            bounds.maxWidth < 420 &&
            MediaQuery.textScalerOf(context).scale(16) > 21;
        final action = TextButton(
          onPressed: () => _showSongReplayHistory(context, track),
          child: Text(
            _t(context, 'View all', 'すべて見る', zh: '查看全部', ko: '모두 보기'),
          ),
        );
        final titleRow = Row(
          children: [
            Icon(Icons.bar_chart_rounded, size: 18, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (!stacked) action,
          ],
        );
        return stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [titleRow, action],
              )
            : titleRow;
      },
    );
    final chart = Column(
      key: inNowPlaying ? const ValueKey('now-playing-replay-chart') : null,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        _SelectableReplayMonths(
          key: ValueKey((
            track.id,
            validAppleMusicCatalogId(track.appleMusicStoreId),
          )),
          months: months,
          maximum: maxCount,
          monthLabels: monthLabels,
          placeholder: recorded
              ? null
              : pending
              ? _LoadingSkeleton(
                  label: _replayLoadingLabel(context),
                  child: const SizedBox(
                    key: ValueKey('song-replay-preview-loading'),
                    height: 48,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _SkeletonBlock(
                        width: double.infinity,
                        height: 36,
                        radius: 8,
                      ),
                    ),
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(unavailable, style: theme.textTheme.bodySmall),
                  ),
                ),
        ),
        Visibility(
          visible: recorded && months.any((bin) => bin.$2 == null),
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _t(
                context,
                '— Not recorded',
                '— 記録なし',
                zh: '— 无记录',
                ko: '— 기록 없음',
              ),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
    if (inNowPlaying) {
      return _FlatNowPlayingReplay(
        heading: heading,
        chart: chart,
        recent: _latestReplayDays(history.exact),
        pending: pending,
      );
    }
    return Semantics(
      container: true,
      label: [title, track.title].join(' · '),
      child: Column(
        key: const ValueKey('song-replay-preview'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          chart,
          OutlinedButton(
            onPressed: () => _showSongReplayHistory(context, track),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    _t(context, 'View all', 'すべてを見る', zh: '查看全部', ko: '전체 보기'),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right_rounded, size: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Entries are sorted oldest to newest. Jump to the preceding local day
// instead of walking every play on a day with lots of recorded listens.
List<SupplementalListeningEvent> _latestReplayDays(
  List<SupplementalListeningEvent> exact,
) {
  final days = <SupplementalListeningEvent>[];
  var end = exact.length;
  while (end > 0 && days.length < 3) {
    final newest = exact[end - 1];
    days.add(newest);
    final local = newest.playedAt.toLocal();
    final midnight = DateTime(local.year, local.month, local.day);
    var low = 0;
    var high = end - 1;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (exact[mid].playedAt.isBefore(midnight)) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    end = low;
  }
  return days;
}

/// The demo generator repeats each example track's last-play date on every
/// snapshot; only its seeded count changes are meaningful for this chart.
class _DemoNowPlayingTrend extends StatelessWidget {
  const _DemoNowPlayingTrend({required this.trackId, required this.history});

  final String trackId;
  final SnapshotHistory history;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final firstMonth = DateTime(now.year, now.month - 11);
    final counts = List<int?>.filled(12, null);
    int? previous;
    for (final sample in history.snapshots) {
      // Keep user snapshots and the replay ledger out of the demo surface.
      if (sample.source != 'demo') continue;
      final tracks = sample.tracks;
      // The demo generator stores its rows sorted by ID.
      var low = 0;
      var high = tracks.length;
      while (low < high) {
        final middle = (low + high) ~/ 2;
        if (tracks[middle].id.compareTo(trackId) < 0) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      final count = low < tracks.length && tracks[low].id == trackId
          ? tracks[low].playCount
          : null;
      final base = previous;
      previous = count;
      if (count == null || base == null) continue;
      final at = sample.capturedAt.toLocal();
      final index =
          (at.year - firstMonth.year) * 12 + at.month - firstMonth.month;
      if (index < 0 || index >= counts.length) continue;
      counts[index] = (counts[index] ?? 0) + math.max(0, count - base);
    }
    final maximum = counts.fold<int>(1, (m, count) => math.max(m, count ?? 0));
    final visible = counts.any((count) => count != null);
    final theme = Theme.of(context);
    final locale = _localeName(context);
    DateTime monthAt(int index) =>
        DateTime(firstMonth.year, firstMonth.month + index);
    final monthLabels = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final index in [0, 5, 11])
          Text(
            DateFormat.MMM(locale).format(monthAt(index)),
            style: theme.textTheme.labelSmall,
          ),
      ],
    );
    return _FlatNowPlayingReplay(
      heading: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: _TrackContextTitle(
          icon: Icons.bar_chart_rounded,
          title: _t(
            context,
            'Sample listening trend',
            'サンプル再生傾向',
            zh: '示例播放趋势',
            ko: '샘플 재생 추세',
          ),
        ),
      ),
      chart: Column(
        key: const ValueKey('now-playing-demo-trend'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t(
              context,
              'Example play counts · Last 12 months',
              'サンプルの再生回数 · 過去12か月',
              zh: '示例播放次数 · 最近12个月',
              ko: '샘플 재생 횟수 · 최근 12개월',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          if (visible)
            _SelectableReplayMonths(
              key: ValueKey(trackId),
              months: [
                for (final (index, count) in counts.indexed)
                  (monthAt(index), count),
              ],
              maximum: maximum,
              monthLabels: monthLabels,
              sample: true,
            )
          else
            SizedBox(
              height: 48,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  _t(
                    context,
                    'No sample counts available',
                    'サンプルの記録がありません',
                    zh: '无样本记录',
                    ko: '예시 기록이 없습니다',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          if (!visible) ...[const SizedBox(height: 3), monthLabels],
        ],
      ),
    );
  }
}

class _FlatNowPlayingReplay extends StatelessWidget {
  const _FlatNowPlayingReplay({
    required this.heading,
    required this.chart,
    this.recent,
    this.pending = false,
  });

  final Widget heading;
  final Widget chart;
  final List<SupplementalListeningEvent>? recent;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outlineVariant;
    return Semantics(
      container: true,
      child: Column(
        key: const ValueKey('song-replay-preview'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: outline),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 5, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                const SizedBox(height: 4),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final dates = recent;
                    if (dates == null) return chart;
                    final size = MediaQuery.sizeOf(context);
                    final wide =
                        constraints.maxWidth >= 640 &&
                        size.width > size.height &&
                        MediaQuery.textScalerOf(context).scale(16) <= 22;
                    final recentPane = _NowPlayingRecentReplay(
                      recent: dates,
                      pending: pending,
                    );
                    if (!wide) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          chart,
                          Divider(height: 24, color: outline),
                          recentPane,
                        ],
                      );
                    }
                    const gap = 36.0;
                    final chartWidth = (constraints.maxWidth - gap) * .58;
                    return Stack(
                      children: [
                        PositionedDirectional(
                          key: const ValueKey('now-playing-replay-divider'),
                          start: chartWidth + gap / 2,
                          top: 0,
                          bottom: 0,
                          width: 1,
                          child: ColoredBox(color: outline),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(width: chartWidth, child: chart),
                            const SizedBox(width: gap),
                            Expanded(child: recentPane),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NowPlayingRecentReplay extends StatelessWidget {
  const _NowPlayingRecentReplay({required this.recent, required this.pending});

  final List<SupplementalListeningEvent> recent;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final local = MaterialLocalizations.of(context);
    final locale = _localeName(context);
    // Include the year outside the current calendar year, especially when all
    // displayed plays precede the trailing chart's time window.
    final year = DateTime.now().year;
    final thisYear = DateFormat.MMMEd(locale);
    final older = DateFormat.yMMMd(locale);
    return Column(
      key: const ValueKey('now-playing-replay-recent'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _t(
            context,
            'Recent play dates',
            '最近聴いた日',
            zh: '最近播放日期',
            ko: '최근 들은 날',
          ),
          style: note,
        ),
        const SizedBox(height: 5),
        if (recent.isEmpty && pending)
          _LoadingSkeleton(
            label: _replayLoadingLabel(context),
            child: const _SkeletonRows(count: 3),
          )
        else if (recent.isEmpty)
          Text(
            _t(
              context,
              'No confirmed play dates yet',
              '日時がわかる記録はまだありません',
              zh: '暂无可确认日期的播放记录',
              ko: '날짜가 확인된 재생 기록이 없습니다',
            ),
            style: note,
          )
        else
          for (final (index, event) in recent.indexed) ...[
            if (index > 0) const Divider(height: 1),
            Padding(
              key: ValueKey('now-playing-replay-date-$index'),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Builder(
                builder: (context) {
                  final at = event.playedAt.toLocal();
                  return Row(
                    children: [
                      Expanded(
                        child: Text(
                          (at.year == year ? thisYear : older).format(at),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        local.formatTimeOfDay(
                          TimeOfDay.fromDateTime(at),
                          alwaysUse24HourFormat:
                              MediaQuery.alwaysUse24HourFormatOf(context),
                        ),
                        style: note,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
      ],
    );
  }
}

String _replayBinCountLabel(BuildContext context, int? count) => count == null
    ? _t(context, 'Not recorded', '記録なし', zh: '未记录', ko: '기록 없음')
    : _playCountLabel(context, count);

String _replayRecordedCountTitle(BuildContext context) =>
    _t(context, 'Recorded plays', '記録された再生回数', zh: '已记录播放次数', ko: '기록된 재생 횟수');

class _ReplayMonthCount extends StatelessWidget {
  const _ReplayMonthCount({required this.count, this.sample = false});

  final int? count;
  final bool sample;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = sample
        ? _t(
            context,
            'Sample play count',
            'サンプルの再生回数',
            zh: '示例播放次数',
            ko: '예시 재생 횟수',
          )
        : _replayRecordedCountTitle(context);
    final value =
        count != null && Localizations.localeOf(context).languageCode == 'en'
        ? MaterialLocalizations.of(context).formatDecimal(count!)
        : _replayBinCountLabel(context, count);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: label),
          const TextSpan(text: '  '),
          TextSpan(
            text: value,
            style: TextStyle(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _ReplayMonthReadout extends StatelessWidget {
  const _ReplayMonthReadout({
    required this.month,
    required this.count,
    this.sample = false,
    this.onOpenMonth,
  });

  final DateTime? month;
  final int? count;
  final bool sample;
  final VoidCallback? onOpenMonth;

  @override
  Widget build(BuildContext context) {
    final selected = month;
    if (selected == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(context).formatMonthYear(selected);
    return Container(
      key: const ValueKey('song-replay-month-readout'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsetsDirectional.only(
        start: 9,
        end: 6,
        top: 5,
        bottom: 5,
      ),
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: theme.colorScheme.primary, width: 3),
        ),
        color: theme.colorScheme.primary.withValues(alpha: .06),
      ),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  date,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                _ReplayMonthCount(count: count, sample: sample),
              ],
            ),
          ),
          if (onOpenMonth != null)
            TextButton(
              key: const ValueKey('song-replay-open-selected-month'),
              onPressed: onOpenMonth,
              child: Text(
                _t(context, 'Open month', '月の記録を見る', zh: '查看该月', ko: '월 기록 보기'),
              ),
            ),
        ],
      ),
    );
  }
}

class _SelectableReplayMonths extends StatefulWidget {
  const _SelectableReplayMonths({
    super.key,
    required this.months,
    required this.maximum,
    required this.monthLabels,
    this.sample = false,
    this.placeholder,
  });

  final List<(DateTime, int?)> months;
  final int maximum;
  final Widget monthLabels;
  final bool sample;
  final Widget? placeholder;

  @override
  State<_SelectableReplayMonths> createState() =>
      _SelectableReplayMonthsState();
}

class _SelectableReplayMonthsState extends State<_SelectableReplayMonths> {
  DateTime? _selected;

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    final selected = widget.months
        .where((bin) => bin.$1 == _selected)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.placeholder case final placeholder?)
          Padding(
            padding: const EdgeInsets.only(
              bottom: _ReplayPlotSelection.markerHeight,
            ),
            child: placeholder,
          )
        else
          SizedBox(
            height: 48 + _ReplayPlotSelection.markerHeight,
            child: Row(
              children: [
                for (final (month, count) in widget.months)
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: local.formatMonthYear(month),
                      value: _replayBinCountLabel(context, count),
                      selected: _selected == month,
                      child: InkWell(
                        key: ValueKey(
                          'select-replay-month-${month.year}-${month.month}',
                        ),
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => setState(() => _selected = month),
                        child: _ReplayPlotSelection(
                          selected: _selected == month,
                          hasPlays: (count ?? 0) > 0,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: _ReplayMonthBar(
                              month: month,
                              count: count,
                              maximum: widget.maximum,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 3),
        SizedBox(width: double.infinity, child: widget.monthLabels),
        if (widget.placeholder == null)
          _ReplayMonthReadout(
            month: selected?.$1,
            count: selected?.$2,
            sample: widget.sample,
          ),
      ],
    );
  }
}

/// The marker sits below the data baseline, never at a height interpretable
/// as a play count. A nonzero bin also gets its outlined plot selection.
class _ReplayPlotSelection extends StatelessWidget {
  const _ReplayPlotSelection({
    required this.selected,
    required this.hasPlays,
    required this.child,
    this.reserveMarker = true,
  });

  static const markerHeight = 8.0;

  final bool selected;
  final bool hasPlays;
  final bool reserveMarker;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!reserveMarker) return child;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: selected && hasPlays
              ? DecoratedBox(
                  key: const ValueKey('song-replay-selected-outline'),
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.primary, width: 1.3),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: ColoredBox(
                    color: colors.primary.withValues(alpha: .08),
                    child: child,
                  ),
                )
              : child,
        ),
        SizedBox(
          height: markerHeight,
          child: selected
              ? Center(
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      key: const ValueKey('song-replay-selected-marker'),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 5),
                    ),
                  ),
                )
              : null,
        ),
      ],
    );
  }
}

class _ReplayMonthBar extends StatelessWidget {
  const _ReplayMonthBar({
    required this.month,
    required this.count,
    required this.maximum,
  });
  final DateTime month;
  final int? count;
  final int maximum;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final binCount = count;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: DecoratedBox(
          key: ValueKey(
            'song-replay-month-${month.year}-${month.month}-${binCount ?? 'missing'}',
          ),
          decoration: BoxDecoration(
            color: binCount == null
                ? colors.outlineVariant
                : binCount == 0
                ? colors.onSurfaceVariant
                : colors.primary,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          ),
          child: SizedBox(
            width: double.infinity,
            height: binCount == null
                ? 1
                : binCount == 0
                ? 3
                : 8 + 38 * binCount / maximum,
          ),
        ),
      ),
    );
  }
}
