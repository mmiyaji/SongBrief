part of '../home_screen.dart';

class _RankingPanel extends ConsumerStatefulWidget {
  const _RankingPanel({
    required this.overview,
    required this.snapshotOverview,
    required this.history,
    required this.snapshotRecordingEnabled,
    required this.includesSupplemental,
    this.historyPending = false,
  });

  final LibraryOverview overview;
  final LibraryOverview snapshotOverview;
  final SnapshotHistory history;
  final bool snapshotRecordingEnabled;
  final bool includesSupplemental;
  final bool historyPending;

  @override
  ConsumerState<_RankingPanel> createState() => _RankingPanelState();
}

class _RankingPanelState extends ConsumerState<_RankingPanel> {
  final _allTimeHeading = GlobalKey(debugLabel: 'all-time-ranking-heading');
  bool _periodWasLoaded = false;

  @override
  Widget build(BuildContext context) {
    final overview = widget.overview;
    final snapshotOverview = widget.snapshotOverview;
    final history = widget.history;
    final snapshotRecordingEnabled = widget.snapshotRecordingEnabled;
    final includesSupplemental = widget.includesSupplemental;
    final historyPending = widget.historyPending;
    final periodPending =
        historyPending ||
        ref.watch(
          musicStatsControllerProvider.select((state) => state.isLoading),
        );
    if (!periodPending) {
      _periodWasLoaded = snapshotRecordingEnabled;
    }
    final scope = ref.watch(rankingScopeProvider);
    // Recent rankings use saved evidence even when supplemental counts are off.
    final rankingPending =
        historyPending &&
        (scope == RankingScope.recent ||
            ref.watch(supplementalHistoryIncludedProvider));
    final entries = rankingPending
        ? const <RankingEntry>[]
        : overview.entriesFor(scope);
    final focus = ref.watch(rankingFocusProvider);
    final visibleCount = ref.watch(
      rankingVisibleCountProvider.select(
        (counts) => counts[scope] ?? RankingVisibleCountController.initialCount,
      ),
    );
    final theme = Theme.of(context);
    final useCompactScopeLabels = MediaQuery.sizeOf(context).width < 480;
    final scopedFocus = focus?.scope == scope ? focus : null;
    final visibleEntries = _visibleRankingEntries(
      entries,
      scopedFocus,
      visibleCount,
    );

    return GlassSurface.section(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (snapshotRecordingEnabled && _periodWasLoaded) ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const ValueKey('all-time-ranking-jump'),
                onPressed: () {
                  final target = _allTimeHeading.currentContext;
                  if (target == null || !target.mounted) return;
                  Scrollable.ensureVisible(
                    target,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: 0.02,
                  );
                },
                icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                label: Text(_t(context, 'All-time rankings', '累計ランキング')),
              ),
            ),
            _PeriodRankingSection(
              overview: overview,
              nativeOverview: snapshotOverview,
              history: history,
              historyPending: periodPending,
            ),
            const SizedBox(height: 24),
            Divider(color: theme.colorScheme.outlineVariant),
            const SizedBox(height: 20),
          ],
          KeyedSubtree(
            key: const ValueKey('all-time-ranking-heading'),
            child: Row(
              key: _allTimeHeading,
              children: [
                Expanded(
                  child: Text(
                    _rankingTitle(context, scope),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                _RankingInfoButton(
                  message: [
                    _rankingSubtitle(context, scope),
                    if (includesSupplemental)
                      _t(
                        context,
                        'Includes playback history outside your library.',
                        'ライブラリ外の再生履歴も含まれます。',
                        zh: '也包含资料库外的播放记录。',
                        ko: '보관함 밖의 재생 기록도 포함됩니다.',
                      ),
                  ].join('\n'),
                ),
                IconButton.filledTonal(
                  onPressed: historyPending
                      ? null
                      : () {
                          ref
                              .read(musicStatsControllerProvider.notifier)
                              .refreshStats();
                        },
                  icon: const Icon(Icons.refresh),
                  tooltip: _t(context, 'Refresh', '更新'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SegmentedButton<RankingScope>(
            expandedInsets: EdgeInsets.zero,
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const WidgetStatePropertyAll(Size.zero),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 4, vertical: 9),
              ),
              side: WidgetStateProperty.resolveWith((states) {
                final selected = states.contains(WidgetState.selected);
                return BorderSide(
                  color: selected
                      ? theme.colorScheme.primary.withValues(alpha: 0.55)
                      : theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.48,
                        ),
                );
              }),
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return theme.colorScheme.primary.withValues(alpha: 0.18);
                }
                return theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.72,
                );
              }),
              foregroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return theme.colorScheme.primary;
                }
                return theme.colorScheme.onSurfaceVariant;
              }),
            ),
            segments: RankingScope.values
                .map(
                  (value) => ButtonSegment<RankingScope>(
                    value: value,
                    label: Text(
                      useCompactScopeLabels
                          ? _rankingScopeCompactLabel(context, value)
                          : _rankingScopeLabel(context, value),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                )
                .toList(),
            selected: {scope},
            onSelectionChanged: (selection) {
              ref.read(rankingFocusProvider.notifier).clear();
              ref.read(rankingScopeProvider.notifier).setScope(selection.first);
            },
          ),
          const SizedBox(height: 14),
          if (rankingPending)
            _LoadingSkeleton(
              label: _listeningHistoryLoadingLabel(context),
              showStatus: true,
              child: const _SkeletonRows(ranked: true),
            )
          else
            _RankingList(
              overview: overview,
              scope: scope,
              entries: visibleEntries,
              showLastPlayedAt: scope == RankingScope.recent,
              focus: scopedFocus,
            ),
          if (visibleEntries.length < entries.length) ...[
            const SizedBox(height: 12),
            _LoadMoreButton(
              shownCount: visibleEntries.length,
              totalCount: entries.length,
              nextCount: RankingVisibleCountController.loadMoreCount,
              onPressed: () {
                ref
                    .read(rankingVisibleCountProvider.notifier)
                    .loadMore(scope, entries.length);
              },
            ),
          ],
          const SizedBox(height: 22),
          _RankingExtensions(
            overview: overview,
            snapshotOverview: snapshotOverview,
            history: history,
            snapshotRecordingEnabled: snapshotRecordingEnabled,
            historyPending: historyPending,
          ),
          const SizedBox(height: 14),
          AdBannerSlot(placement: _t(context, 'Rankings', 'ランキング')),
        ],
      ),
    );
  }
}

class _RankingInfoButton extends StatefulWidget {
  const _RankingInfoButton({required this.message});

  final String message;

  @override
  State<_RankingInfoButton> createState() => _RankingInfoButtonState();
}

class _RankingInfoButtonState extends State<_RankingInfoButton> {
  final _tooltipKey = GlobalKey<TooltipState>();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      key: _tooltipKey,
      message: widget.message,
      triggerMode: TooltipTriggerMode.manual,
      constraints: const BoxConstraints(maxWidth: 300),
      excludeFromSemantics: true,
      child: Semantics(
        label: _t(
          context,
          'About this ranking',
          'ランキングの集計方法',
          zh: '排名的统计方式',
          ko: '순위 집계 방법',
        ),
        hint: widget.message,
        child: IconButton(
          key: const ValueKey('ranking-info-button'),
          onPressed: () => _tooltipKey.currentState?.ensureTooltipVisible(),
          icon: const Icon(Icons.info_outline_rounded),
        ),
      ),
    );
  }
}

class _RankingExtensions extends StatelessWidget {
  const _RankingExtensions({
    required this.overview,
    required this.snapshotOverview,
    required this.history,
    required this.snapshotRecordingEnabled,
    required this.historyPending,
  });

  final LibraryOverview overview;
  final LibraryOverview snapshotOverview;
  final SnapshotHistory history;
  final bool snapshotRecordingEnabled;
  final bool historyPending;

  @override
  Widget build(BuildContext context) {
    final rediscoveryItems = historyPending
        ? const <_RankingInsightItem>[]
        : _rediscoveryRankingItems(overview);
    final showSnapshotSections =
        !historyPending &&
        snapshotRecordingEnabled &&
        history.snapshots.length >= 2;
    final showSnapshotHint =
        !historyPending &&
        snapshotRecordingEnabled &&
        history.snapshots.length < 2;

    if (!historyPending &&
        !showSnapshotSections &&
        !showSnapshotHint &&
        rediscoveryItems.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Same icon size, gap and indented description as
        // _RankingInsightSection so all section headings share one column.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.auto_graph_rounded,
              color: theme.colorScheme.primary,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t(context, 'More rankings', 'ランキングを深掘り'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _t(
                      context,
                      'The main ranking stays above. These views add period, momentum, rediscovery, and movement context.',
                      '上のメインランキングはそのままに、期間・勢い・再発見・順位変動の視点を追加します。',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (historyPending) ...[
          const SizedBox(height: 16),
          _LoadingSkeleton(
            label: _listeningHistoryLoadingLabel(context),
            child: const _SkeletonRows(ranked: true, count: 2),
          ),
        ] else if (showSnapshotSections) ...[
          const SizedBox(height: 16),
          _RisingRankingSection(overview: snapshotOverview, history: history),
          const SizedBox(height: 18),
          _RankMovementSection(overview: snapshotOverview, history: history),
        ] else if (showSnapshotHint) ...[
          const SizedBox(height: 16),
          _RankingInsightEmpty(
            text: _t(
              context,
              'Period, rising, and rank-change rankings appear after records from two different days are available.',
              '期間別・急上昇・順位変動ランキングは、別の日の記録がもう1回分たまると表示できます。',
            ),
          ),
        ],
        if (rediscoveryItems.isNotEmpty) ...[
          const SizedBox(height: 18),
          _RediscoveryRankingSection(
            overview: overview,
            items: rediscoveryItems,
          ),
        ],
      ],
    );
  }
}

CalendarRankingResult _calculatePeriodRanking(
  (
    CalendarPeriod,
    SnapshotHistory,
    String,
    bool,
    List<LibraryTrack>,
    List<SupplementalListeningEvent>,
    DateTime,
  )
  data,
) => CalendarRankingResult.fromHistory(
  data.$1,
  data.$2,
  activeFilterSignature: data.$3,
  allowLegacyUnfiltered: data.$4,
  nativeTracks: data.$5,
  datedEvents: data.$6,
  now: data.$7,
);

class _PeriodRankingSection extends ConsumerStatefulWidget {
  const _PeriodRankingSection({
    required this.overview,
    required this.nativeOverview,
    required this.history,
    required this.historyPending,
  });

  final LibraryOverview overview;
  final LibraryOverview nativeOverview;
  final SnapshotHistory history;
  final bool historyPending;

  @override
  ConsumerState<_PeriodRankingSection> createState() =>
      _PeriodRankingSectionState();
}

class _PeriodRankingSectionState extends ConsumerState<_PeriodRankingSection> {
  CalendarPeriod _period = CalendarPeriod.month(DateTime.now());
  Future<CalendarRankingResult>? _result;
  Object? _lastHistory;
  Object? _lastNativeOverview;
  List<SupplementalListeningEvent>? _lastSupplemental;
  Object? _lastRepository;
  String? _lastFilter;
  bool? _lastDemo;
  CalendarPeriod? _lastPeriod;
  int _generation = 0;
  Future<void> _queryTail = Future.value();
  DateTime? _knownEarliest;
  bool _earliestDirty = true;
  bool _wasPending = false;
  CalendarRankingResult? _resolvedDisplay;
  CalendarPeriod? _resolvedPeriod;
  // Insertion-ordered bounded result cache. No raw snapshots or artwork retained.
  final _cache = <CalendarPeriod, CalendarRankingResult>{};
  final _inFlight = <CalendarPeriod, Future<CalendarRankingResult>>{};
  CalendarRankingResult? _projectedResult;
  LibraryOverview? _projectedOverview;
  List<_RankingInsightItem> _projectedItems = const [];

  List<_RankingInsightItem> _itemsFor(CalendarRankingResult data) {
    if (!identical(_projectedResult, data) ||
        !identical(_projectedOverview, widget.overview)) {
      _projectedResult = data;
      _projectedOverview = widget.overview;
      _projectedItems = [
        for (final delta in data.trackDeltas) _itemForDelta(delta),
      ];
    }
    return _projectedItems;
  }

  _RankingInsightItem _itemForDelta(TrackCounterDelta delta) {
    final stable = isStableCalendarTrackId(delta.id);
    LibraryTrack? track;
    if (stable) {
      track = _libraryTrackForDelta(widget.overview, delta);
    } else {
      // A synthetic ID may be shared by several releases: never open a
      // different album's details just because the raw ID happens to match.
      String normalized(String value) => value.trim().toLowerCase();
      track = widget.overview
          .tracksForArtist(delta.artist)
          .where(
            (candidate) =>
                normalized(candidate.title) == normalized(delta.title) &&
                normalized(candidate.albumTitle) ==
                    normalized(delta.albumTitle),
          )
          .firstOrNull;
    }
    return _RankingInsightItem(
      trackId:
          track?.id ??
          (stable
              ? delta.id
              : 'calendar-unmatched:${Uri.encodeComponent(delta.id)}:${Uri.encodeComponent(delta.albumTitle)}'),
      title: track?.title ?? delta.title,
      subtitle:
          '${track?.artist ?? delta.artist} - ${track?.albumTitle ?? delta.albumTitle}',
      value: delta.playDelta,
    );
  }

  bool _sameDatedEvidence(
    List<SupplementalListeningEvent>? previous,
    List<SupplementalListeningEvent> current,
  ) {
    if (identical(previous, current)) return true;
    if (previous == null || previous.length != current.length) return false;
    for (var i = 0; i < current.length; i++) {
      final a = previous[i];
      final b = current[i];
      if (a.playedAt != b.playedAt ||
          a.isObservation != b.isObservation ||
          a.track.id != b.track.id ||
          a.track.title != b.track.title ||
          a.track.artist != b.track.artist ||
          a.track.albumTitle != b.track.albumTitle ||
          a.track.albumArtist != b.track.albumArtist) {
        return false;
      }
    }
    return true;
  }

  void _invalidate({bool keepDisplay = false}) {
    ++_generation;
    _cache.clear();
    _inFlight.clear();
    _projectedResult = null;
    _projectedOverview = null;
    _projectedItems = const [];
    _result = null;
    _lastPeriod = null;
    _earliestDirty = true;
    if (!keepDisplay) {
      _resolvedDisplay = null;
      _resolvedPeriod = null;
    }
  }

  void _choose(CalendarPeriod period) {
    if (_period == period) return;
    setState(() => _period = period);
  }

  String _label(BuildContext context, CalendarPeriod period) =>
      period.unit == CalendarRankingUnit.month
      ? MaterialLocalizations.of(context).formatMonthYear(period.start)
      : DateFormat.y(_localeName(context)).format(period.start);

  Future<void> _choosePeriod(
    CalendarPeriod period,
    CalendarPeriod oldest,
    CalendarPeriod newest,
  ) async {
    final count = period.unit == CalendarRankingUnit.year
        ? newest.start.year - oldest.start.year + 1
        : 12 * (newest.start.year - oldest.start.year) +
              newest.start.month -
              oldest.start.month +
              1;
    final chosen = await showModalBottomSheet<CalendarPeriod>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          children: [
            Text(
              _t(sheetContext, 'Choose period', '期間を選択'),
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            Expanded(
              child: ListView.builder(
                itemCount: count,
                itemBuilder: (context, index) {
                  final option = newest.shift(-index);
                  return ListTile(
                    title: Text(_label(context, option)),
                    selected: option == period,
                    trailing: option == period ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.of(sheetContext).pop(option),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (mounted && chosen != null) _choose(chosen);
  }

  CalendarPeriod _at(CalendarRankingUnit unit, DateTime date) =>
      unit == CalendarRankingUnit.month
      ? CalendarPeriod.month(date)
      : CalendarPeriod.year(date);

  Future<CalendarRankingResult> _load(
    CalendarPeriod period,
    LibraryFilterPreferences filters,
    List<SupplementalListeningEvent> events,
    DateTime now,
  ) {
    final cached = _cache.remove(period);
    if (cached != null) {
      _cache[period] = cached;
      return SynchronousFuture(cached);
    }
    final pending = _inFlight[period];
    if (pending != null) return pending;
    final repository = ref.read(musicStatsRepositoryProvider);
    final isDemo = widget.nativeOverview.isDemo;
    final displayedHistory = widget.history;
    final tracks = widget.nativeOverview.tracks
        .where((track) => !filters.excludes(track))
        .toList(growable: false);
    final native =
        !isDemo && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final generation = _generation;
    bool obsolete() => !mounted || generation != _generation;
    Future<CalendarRankingResult> read() async {
      if (obsolete() || (native && _lastPeriod != period)) {
        throw StateError('Superseded period request');
      }
      if (native) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        // A queued request is unnecessary unless still selected. Already
        // running reads may finish in this generation and fill the LRU.
        if (obsolete() || _lastPeriod != period) {
          throw StateError('Superseded period request');
        }
      }
      final history = await repository.loadCalendarPeriodHistory(
        period,
        displayedHistory: displayedHistory,
        isDemo: isDemo,
      );
      if (obsolete()) throw StateError('Superseded period request');
      final input = (
        period,
        history,
        filters.snapshotSignature,
        filters.isEmpty,
        tracks,
        events,
        now,
      );
      final result = native
          ? await compute(
              _calculatePeriodRanking,
              input,
              debugLabel: 'calendar ranking comparison',
            )
          : _calculatePeriodRanking(input);
      if (obsolete()) throw StateError('Superseded period request');
      _cache[period] = result;
      // Keep six recent periods at most, with an entry-count bound as well.
      while (_cache.length > 6 ||
          (_cache.length > 1 &&
              _cache.values.fold<int>(0, (n, r) => n + r.trackDeltas.length) >
                  30000)) {
        _cache.remove(_cache.keys.first);
      }
      return result;
    }

    late final Future<CalendarRankingResult> task;
    final work = native ? _queryTail.then((_) => read()) : read();
    task = work.whenComplete(() {
      if (identical(_inFlight[period], task)) _inFlight.remove(period);
    });
    _inFlight[period] = task;
    if (native) {
      _queryTail = task.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
    }
    return task;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final filters = ref.watch(libraryFilterPreferencesProvider);
    final signature = filters.snapshotSignature;
    final events = ref.watch(countedSupplementalEventsProvider);
    final repository = ref.watch(musicStatsRepositoryProvider);
    final refresh = ref.watch(statsRefreshInFlightProvider);
    final pending = widget.historyPending || refresh;
    final evidenceChanged =
        !identical(_lastHistory, widget.history) ||
        !identical(_lastNativeOverview, widget.nativeOverview) ||
        !_sameDatedEvidence(_lastSupplemental, events) ||
        _lastFilter != signature ||
        _lastDemo != widget.nativeOverview.isDemo;
    final repositoryChanged = _lastRepository != repository;
    if (evidenceChanged || repositoryChanged || (pending && !_wasPending)) {
      // A refresh keeps the current stats on screen. Keep their resolved
      // period rows at the same height, but never retain rows when the actual
      // history, filter, library or dated evidence has changed.
      _invalidate(
        keepDisplay:
            !evidenceChanged && (pending || _wasPending || !repositoryChanged),
      );
      _lastHistory = widget.history;
      _lastNativeOverview = widget.nativeOverview;
      _lastSupplemental = events;
      _lastRepository = repository;
      _lastFilter = signature;
      _lastDemo = widget.nativeOverview.isDemo;
    }
    _wasPending = pending;
    if (!pending && _earliestDirty) {
      DateTime? earliest = widget.history.snapshots.firstOrNull?.capturedAt
          .toLocal();
      void consider(DateTime? date) {
        if (date != null &&
            !date.isAfter(now) &&
            (earliest == null || date.isBefore(earliest!))) {
          earliest = date.toLocal();
        }
      }

      // Dates can precede the first retained snapshot; only genuine dated
      // records extend the selectable range, never lifetime counters.
      for (final track in widget.nativeOverview.tracks) {
        if (track.playCount >= 0 &&
            !track.lastPlayedAtIsObservation &&
            !filters.excludes(track)) {
          consider(track.lastPlayedAt);
        }
      }
      for (final event in events) {
        if (!event.isObservation) consider(event.playedAt);
      }
      _knownEarliest = earliest;
      _earliestDirty = false;
    }
    final earliest = _knownEarliest ?? now;
    final unit = _period.unit;
    final newest = _at(unit, now);
    final oldest = _at(unit, earliest.isBefore(now) ? earliest : now);
    final period = _period.start.isBefore(oldest.start)
        ? oldest
        : (_period.start.isAfter(newest.start) ? newest : _period);
    if (!pending && (_result == null || _lastPeriod != period)) {
      _lastPeriod = period;
      _result = _load(period, filters, events, now);
    }
    final title = _t(
      context,
      'Period rankings',
      '期間別ランキング',
      zh: '期间排行',
      ko: '기간별 순위',
    );
    final theme = Theme.of(context);
    Widget renderResult(BuildContext context, CalendarRankingResult data) {
      if (data.validIntervals == 0 && data.datedEvidenceCount == 0) {
        return _RankingInsightEmpty(
          text: _t(context, 'No records', '記録なし', zh: '无记录', ko: '기록 없음'),
        );
      }
      final items = _itemsFor(data);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (items.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                _t(
                  context,
                  'Recorded plays',
                  '記録済みの再生',
                  zh: '已记录的播放',
                  ko: '기록된 재생',
                ),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          _RankingInsightList(
            title: title,
            overview: widget.overview,
            items: items,
            emptyText: _t(
              context,
              'No recorded plays',
              '記録上の再生なし',
              zh: '无已记录播放',
              ko: '기록된 재생 없음',
            ),
            metricBuilder: (context, item) =>
                _playCountLabel(context, item.value),
            detailBuilder: (context, item) => '',
            showBars: true,
          ),
        ],
      );
    }

    final retained = _resolvedPeriod == period ? _resolvedDisplay : null;
    return _RankingInsightSection(
      icon: Icons.date_range_rounded,
      title: title,
      subtitle: '',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<CalendarRankingUnit>(
            key: const ValueKey('calendar-ranking-unit'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: CalendarRankingUnit.month,
                label: Text(_t(context, 'Month', '月')),
              ),
              ButtonSegment(
                value: CalendarRankingUnit.year,
                label: Text(_t(context, 'Year', '年')),
              ),
            ],
            selected: {unit},
            onSelectionChanged: pending
                ? null
                : (selection) => _choose(_at(selection.single, period.start)),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                key: const ValueKey('calendar-ranking-previous'),
                tooltip: _t(
                  context,
                  'Previous period',
                  '前の期間',
                  zh: '上一期间',
                  ko: '이전 기간',
                ),
                onPressed: !pending && period.start.isAfter(oldest.start)
                    ? () => _choose(period.shift(-1))
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: TextButton(
                  key: const ValueKey('calendar-ranking-heading'),
                  onPressed: pending
                      ? null
                      : () => _choosePeriod(period, oldest, newest),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          _label(context, period),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                    ],
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('calendar-ranking-next'),
                tooltip: _t(
                  context,
                  'Next period',
                  '次の期間',
                  zh: '下一期间',
                  ko: '다음 기간',
                ),
                onPressed: !pending && period.start.isBefore(newest.start)
                    ? () => _choose(period.shift(1))
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          if (period.isCurrent(now))
            Text(
              _t(context, 'Counting in progress', '集計中'),
              textAlign: TextAlign.center,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          const SizedBox(height: 10),
          if (pending)
            if (retained != null)
              IgnorePointer(child: renderResult(context, retained))
            else
              Semantics(
                label: _listeningHistoryLoadingLabel(context),
                child: const _SkeletonRows(ranked: true, count: 2),
              )
          else
            FutureBuilder<CalendarRankingResult>(
              future: _result,
              builder: (context, snapshot) {
                // A refresh of unchanged evidence may briefly keep the same
                // resolved period; never show another period or invalidated data.
                if (snapshot.connectionState != ConnectionState.done) {
                  if (retained != null) {
                    return IgnorePointer(
                      child: renderResult(context, retained),
                    );
                  }
                  return _LoadingSkeleton(
                    label: _listeningHistoryLoadingLabel(context),
                    child: const _SkeletonRows(ranked: true, count: 2),
                  );
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  _resolvedDisplay = null;
                  _resolvedPeriod = null;
                  return Column(
                    children: [
                      _RankingInsightEmpty(
                        text: _t(
                          context,
                          'Could not load',
                          '取得できません',
                          zh: '无法载入',
                          ko: '불러올 수 없음',
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _result = null),
                        child: Text(
                          _t(context, 'Retry', '再試行', zh: '重试', ko: '다시 시도'),
                        ),
                      ),
                    ],
                  );
                }
                final data = snapshot.requireData;
                _resolvedDisplay = data;
                _resolvedPeriod = period;
                return renderResult(context, data);
              },
            ),
        ],
      ),
    );
  }
}

class _RisingRankingSection extends StatelessWidget {
  const _RisingRankingSection({required this.overview, required this.history});

  final LibraryOverview overview;
  final SnapshotHistory history;

  @override
  Widget build(BuildContext context) {
    final items = _risingRankingItems(overview: overview, history: history);
    final title = _t(context, 'Rising now', '急上昇');
    return _RankingInsightSection(
      icon: Icons.trending_up_rounded,
      title: title,
      subtitle: _t(
        context,
        'Biggest increases since the previous daily record.',
        '前回の聴取記録から伸びた曲です。',
      ),
      child: _RankingInsightList(
        title: title,
        overview: overview,
        items: items,
        emptyText: _t(
          context,
          'No recent increases were found yet.',
          '直近の増加はまだ見つかりません。',
        ),
        metricBuilder: (context, item) =>
            '+${_numberFormat(context).format(item.value)}',
        detailBuilder: (context, item) =>
            _t(context, 'since previous record', '前回比'),
      ),
    );
  }
}

class _RediscoveryRankingSection extends StatelessWidget {
  const _RediscoveryRankingSection({
    required this.overview,
    required this.items,
  });

  final LibraryOverview overview;
  final List<_RankingInsightItem> items;

  @override
  Widget build(BuildContext context) {
    final title = _t(context, 'Rediscovery', '再発見');
    return _RankingInsightSection(
      icon: Icons.history_toggle_off_rounded,
      title: title,
      subtitle: _t(
        context,
        'High-play favorites that have been quiet for 90 days or more.',
        '再生回数は多いのに90日以上聴いていない曲です。',
      ),
      child: _RankingInsightList(
        title: title,
        overview: overview,
        items: items,
        emptyText: _t(
          context,
          'No rediscovery candidates right now.',
          '今は再発見候補がありません。',
        ),
        metricBuilder: (context, item) => _t(
          context,
          '${_numberFormat(context).format(item.value)}d',
          '${_numberFormat(context).format(item.value)}日',
          zh: '${_numberFormat(context).format(item.value)}天',
          ko: '${_numberFormat(context).format(item.value)}일',
          template: "{0}d",
          values: () => [_numberFormat(context).format(item.value)],
        ),
        detailBuilder: (context, item) => _t(context, 'not played', '未再生'),
      ),
    );
  }
}

class _RankMovementSection extends StatelessWidget {
  const _RankMovementSection({required this.overview, required this.history});

  final LibraryOverview overview;
  final SnapshotHistory history;

  @override
  Widget build(BuildContext context) {
    final items = _rankMovementItems(overview: overview, history: history);
    final title = _t(context, 'Rank changes', '順位変動');
    return _RankingInsightSection(
      icon: Icons.swap_vert_rounded,
      title: title,
      subtitle: _t(
        context,
        'Largest ranking movements compared with the previous record.',
        '前回の記録時点の順位から大きく動いた曲です。',
      ),
      child: _RankingInsightList(
        title: title,
        overview: overview,
        items: items,
        emptyText: _t(
          context,
          'No ranking movement was found yet.',
          '順位変動はまだ見つかりません。',
        ),
        metricBuilder: (context, item) {
          final movement = item.value;
          if (movement > 0) {
            return '+$movement';
          }
          return movement.toString();
        },
        detailBuilder: (context, item) {
          final previousRank = item.previousRank;
          final currentRank = item.currentRank;
          if (previousRank == null || currentRank == null) {
            return _t(context, 'rank movement', '順位変動');
          }
          return _t(
            context,
            '#$previousRank to #$currentRank',
            '#$previousRank → #$currentRank',
            zh: '#$previousRank → #$currentRank',
            ko: '#$previousRank → #$currentRank',
            template: "#{0} to #{1}",
            values: () => [previousRank, currentRank],
          );
        },
      ),
    );
  }
}

class _RankingInsightSection extends StatelessWidget {
  const _RankingInsightSection({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.primary, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        child,
      ],
    );
  }
}

class _RankingInsightList extends StatelessWidget {
  const _RankingInsightList({
    required this.title,
    required this.overview,
    required this.items,
    required this.emptyText,
    required this.metricBuilder,
    required this.detailBuilder,
    this.showBars = false,
  });

  final bool showBars;
  final String title;
  final LibraryOverview overview;
  final List<_RankingInsightItem> items;
  final String emptyText;
  final String Function(BuildContext context, _RankingInsightItem item)
  metricBuilder;
  final String Function(BuildContext context, _RankingInsightItem item)
  detailBuilder;

  static const _previewCount = 5;

  Widget _buildRow(BuildContext context, int index) {
    final item = items[index];
    return _RankingInsightRow(
      rank: index + 1,
      overview: overview,
      item: item,
      metric: metricBuilder(context, item),
      detail: detailBuilder(context, item),
      barFraction: showBars && items.first.value > 0
          ? (item.value / items.first.value).clamp(0.0, 1.0)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return _RankingInsightEmpty(text: emptyText);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (
          var index = 0;
          index < math.min(_previewCount, items.length);
          index++
        )
          _buildRow(context, index),
        if (items.length > _previewCount)
          TextButton.icon(
            onPressed: () => _showSongListSheet(
              context,
              title: title,
              itemCount: items.length,
              itemBuilder: _buildRow,
            ),
            icon: const Icon(Icons.list_rounded),
            label: Text(_seeAllSongsLabel(context, items.length)),
          ),
      ],
    );
  }
}

class _RankingInsightRow extends ConsumerWidget {
  const _RankingInsightRow({
    required this.rank,
    required this.overview,
    required this.item,
    required this.metric,
    required this.detail,
    this.barFraction,
  });

  final double? barFraction;
  final int rank;
  final LibraryOverview overview;
  final _RankingInsightItem item;
  final String metric;
  final String detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final track = overview.trackById(item.trackId);
    final artwork = track == null
        ? const AsyncData<Uint8List?>(null)
        : ref.watch(trackArtworkProvider(track.id));
    final entry = RankingEntry(
      title: item.title,
      subtitle: item.subtitle,
      playCount: item.value.abs(),
      skipCount: 0,
      listeningSeconds: 0,
      kind: RankingEntryKind.track,
      representativeTrackId: item.trackId,
    );
    final metricColor = item.value < 0
        ? theme.colorScheme.tertiary
        : theme.colorScheme.primary;
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '$rank',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          _RankingArtwork(
            entry: entry,
            track: track,
            artwork: artwork,
            scope: RankingScope.tracks,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (barFraction != null) ...[
                  const SizedBox(height: 6),
                  ExcludeSemantics(
                    child: SizedBox(
                      height: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(
                            widthFactor: barFraction,
                            heightFactor: 1,
                            alignment: AlignmentDirectional.centerStart,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 88,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (barFraction != null)
                  Text(
                    metric,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: metricColor,
                      fontWeight: FontWeight.w900,
                    ),
                  )
                else ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: metricColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: metricColor.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      child: Text(
                        metric,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: metricColor,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (barFraction != null && track == null)
            const SizedBox(width: 18)
          else if (track != null)
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
        ],
      ),
    );

    if (track == null) {
      return content;
    }
    final native = ref.watch(
      musicStatsControllerProvider.select((s) => s.value?.overview),
    );

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _showTrackDetailSheet(
        context,
        native?.trackById(item.trackId) ?? track,
        isSupplemental: native != null && _isOutsideLibrary(native, track),
      ),
      child: content,
    );
  }
}

class _RankingInsightEmpty extends StatelessWidget {
  const _RankingInsightEmpty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.28,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.28),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(
              Icons.info_outline_rounded,
              color: theme.colorScheme.onSurfaceVariant,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankingInsightItem {
  const _RankingInsightItem({
    required this.trackId,
    required this.title,
    required this.subtitle,
    required this.value,
    this.previousRank,
    this.currentRank,
  });

  final String trackId;
  final String title;
  final String subtitle;
  final int value;
  final int? previousRank;
  final int? currentRank;
}

List<_RankingInsightItem> _risingRankingItems({
  required LibraryOverview overview,
  required SnapshotHistory history,
}) {
  final delta = history.latestDelta;
  if (delta == null) {
    return const [];
  }
  return _rankingItemsFromDeltas(overview, delta.trackDeltas);
}

List<_RankingInsightItem> _rediscoveryRankingItems(LibraryOverview overview) {
  final now = DateTime.now();
  final ranked = overview.tracksByPlayCount;
  final thresholdIndex = ranked.isEmpty
      ? 0
      : math.min(ranked.length - 1, (ranked.length * 0.65).floor());
  final minimumPlays = ranked.isEmpty
      ? 5
      : math.max(5, ranked[thresholdIndex].playCount);
  final items = <_RankingInsightItem>[];
  for (final track in ranked) {
    final playedAt = track.lastPlayedAt;
    if (playedAt == null) {
      continue;
    }
    final daysSincePlayed = now.difference(playedAt).inDays;
    if (track.playCount < minimumPlays || daysSincePlayed < 90) {
      continue;
    }
    items.add(
      _RankingInsightItem(
        trackId: track.id,
        title: track.title,
        subtitle: '${track.artist} - ${track.albumTitle}',
        value: daysSincePlayed,
      ),
    );
  }
  return List.unmodifiable(items);
}

List<_RankingInsightItem> _rankMovementItems({
  required LibraryOverview overview,
  required SnapshotHistory history,
}) {
  final previous = history.previous;
  if (previous == null) {
    return const [];
  }

  final previousRanks = _snapshotTrackRanks(previous);
  final items = <_RankingInsightItem>[];
  for (final indexed in overview.tracksByPlayCount.indexed) {
    final track = indexed.$2;
    final currentRank = indexed.$1 + 1;
    final previousRank = previousRanks[track.id];
    if (previousRank == null) {
      continue;
    }
    final movement = previousRank - currentRank;
    if (movement == 0) {
      continue;
    }
    items.add(
      _RankingInsightItem(
        trackId: track.id,
        title: track.title,
        subtitle: '${track.artist} - ${track.albumTitle}',
        value: movement,
        previousRank: previousRank,
        currentRank: currentRank,
      ),
    );
  }
  items.sort((a, b) {
    final byMagnitude = b.value.abs().compareTo(a.value.abs());
    if (byMagnitude != 0) {
      return byMagnitude;
    }
    final byDirection = b.value.compareTo(a.value);
    if (byDirection != 0) {
      return byDirection;
    }
    return (a.currentRank ?? 999999).compareTo(b.currentRank ?? 999999);
  });
  return List.unmodifiable(items);
}

List<_RankingInsightItem> _rankingItemsFromDeltas(
  LibraryOverview overview,
  Iterable<TrackCounterDelta> deltas,
) {
  final items = <_RankingInsightItem>[];
  for (final delta in deltas) {
    // The delta can carry another device's ID for the same song.
    final track = delta.playDelta <= 0
        ? null
        : _libraryTrackForDelta(overview, delta);
    if (track == null) {
      continue;
    }
    items.add(
      _RankingInsightItem(
        trackId: track.id,
        title: delta.title,
        subtitle: '${delta.artist} - ${delta.albumTitle}',
        value: delta.playDelta,
      ),
    );
  }
  return List.unmodifiable(items);
}

Map<String, int> _snapshotTrackRanks(DailyLibrarySnapshot snapshot) {
  final tracks = snapshot.tracks.toList(growable: false)
    ..sort((a, b) {
      final byPlays = b.playCount.compareTo(a.playCount);
      if (byPlays != 0) {
        return byPlays;
      }
      final bySeconds = b.listeningSeconds.compareTo(a.listeningSeconds);
      if (bySeconds != 0) {
        return bySeconds;
      }
      return a.title.compareTo(b.title);
    });
  return {for (final indexed in tracks.indexed) indexed.$2.id: indexed.$1 + 1};
}
