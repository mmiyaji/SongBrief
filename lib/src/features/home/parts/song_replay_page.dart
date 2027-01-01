part of '../home_screen.dart';

enum _ReplayPeriod { year, month, all }

void _showSongReplayHistory(BuildContext context, LibraryTrack track) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => _SongReplayPage(selected: track)),
  );
}

class _SongReplayPage extends ConsumerStatefulWidget {
  const _SongReplayPage({required this.selected});

  final LibraryTrack selected;

  @override
  ConsumerState<_SongReplayPage> createState() => _SongReplayPageState();
}

class _SongReplayPageState extends ConsumerState<_SongReplayPage> {
  _ReplayPeriod _period = _ReplayPeriod.year;
  DateTime? _anchor;
  int? _day;
  int _recordPage = 0;
  static const _recordsPerPage = 24;

  void _openMonth(DateTime month) => setState(() {
    _anchor = month;
    _period = _ReplayPeriod.month;
    _day = null;
    _recordPage = 0;
  });

  void _openYear(int year) => setState(() {
    _anchor = DateTime(year, 1);
    _period = _ReplayPeriod.year;
    _day = null;
    _recordPage = 0;
  });

  Future<void> _choosePeriod(
    DateTime current,
    int lowerYear,
    DateTime now,
  ) async {
    final isYear = _period == _ReplayPeriod.year;
    final count = isYear
        ? now.year - lowerYear + 1
        : (now.year - lowerYear) * 12 + now.month;
    final chosen = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final locale = Localizations.localeOf(sheetContext).toLanguageTag();
        final local = MaterialLocalizations.of(sheetContext);
        return SafeArea(
          child: Column(
            children: [
              Text(
                _t(
                  sheetContext,
                  'Choose period',
                  '期間を選ぶ',
                  zh: '选择期间',
                  ko: '기간 선택',
                ),
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: count,
                  itemBuilder: (context, index) {
                    final date = isYear
                        ? DateTime(now.year - index)
                        : DateTime(now.year, now.month - index);
                    final selected = isYear
                        ? date.year == current.year
                        : DateUtils.isSameMonth(date, current);
                    return ListTile(
                      title: Text(
                        isYear
                            ? DateFormat.y(locale).format(date)
                            : local.formatMonthYear(date),
                      ),
                      selected: selected,
                      trailing: selected ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.of(sheetContext).pop(date),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || chosen == null) return;
    setState(() {
      _anchor = chosen;
      _day = null;
      _recordPage = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Resolve only this route's selected item; never follow the player here.
    final overview = ref.watch(
      musicStatsControllerProvider.select((s) => s.value?.overview),
    );
    final track = _currentSelectedReplayTrack(ref, widget.selected, overview);
    final selection = _ReplaySelection(track);
    final replay = ref.watch(_songReplayHistoryProvider(selection));
    final history =
        _usableSongReplay(ref, selection, replay) ?? _emptyReplayHistory;
    final artwork = ref.watch(trackArtworkProvider(track.id));
    final now = DateTime.now();
    final evidenceDates = [
      for (final event in history.exact) event.playedAt.toLocal(),
      for (final event in history.observed) event.playedAt.toLocal(),
      for (final range in history.intervals) ...[
        range.start.toLocal(),
        range.end.toLocal(),
      ],
    ]..sort();
    final first = evidenceDates.firstOrNull ?? now;
    // Follow restored evidence until the user chooses a date.
    final suggested =
        history.exact.lastOrNull?.playedAt.toLocal() ??
        evidenceDates.lastOrNull ??
        now;
    final anchor = _anchor ?? (suggested.isAfter(now) ? now : suggested);
    final lowerYear = math.min(math.max(1900, first.year), now.year);
    final effectiveYear = anchor.year.clamp(lowerYear, now.year);
    final effectiveMonth = DateTime(
      effectiveYear,
      effectiveYear == now.year
          ? math.min(anchor.month, now.month)
          : anchor.month,
    );
    final periodStart = _period == _ReplayPeriod.month
        ? effectiveMonth
        : DateTime(effectiveYear);
    final periodEnd = _period == _ReplayPeriod.month
        ? DateTime(effectiveYear, effectiveMonth.month + 1)
        : DateTime(effectiveYear + 1);
    bool inPeriod(SupplementalListeningEvent event) =>
        _period == _ReplayPeriod.all ||
        (!event.playedAt.isBefore(periodStart) &&
            event.playedAt.isBefore(periodEnd));
    final exact = history.exact.where(inPeriod).toList(growable: false);
    final observed = history.observed.where(inPeriod).toList(growable: false);
    final uncertain = history.intervals
        .where(
          (interval) =>
              interval.undatedPlays > 0 &&
              (_period == _ReplayPeriod.all ||
                  interval.end.isAfter(periodStart) &&
                      interval.start.isBefore(periodEnd)),
        )
        .toList(growable: false);
    final hasUnattributedPlays = history.ambiguousIntervals.any(
      (window) =>
          _period == _ReplayPeriod.all ||
          window.$2.isAfter(periodStart) && window.$1.isBefore(periodEnd),
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locale = _localeName(context);
    final local = MaterialLocalizations.of(context);
    final rangeCount = _period == _ReplayPeriod.all
        ? (exact.isNotEmpty
              ? exact.length
              : history.countFor(DateTime(lowerYear), DateTime(now.year + 1)))
        : history.countFor(periodStart, periodEnd);
    final pendingWithoutDates =
        exact.isEmpty && (replay.isLoading || _replayHistoryPending(ref));
    final outside = overview != null && _isOutsideLibrary(overview, track);
    final labels = [
      _t(context, 'Year', '年', zh: '年', ko: '연도'),
      _t(context, 'Month', '月', zh: '月', ko: '월'),
      _t(context, 'All time', '全期間', zh: '全部', ko: '전체'),
    ];
    DateTime offset(int direction) => _period == _ReplayPeriod.year
        ? DateTime(effectiveYear + direction)
        : DateTime(effectiveYear, effectiveMonth.month + direction);
    bool canMove(int direction) {
      final candidate = offset(direction);
      return candidate.year >= lowerYear &&
          (candidate.year < now.year ||
              candidate.year == now.year &&
                  (_period == _ReplayPeriod.year ||
                      candidate.month <= now.month));
    }

    return Scaffold(
      key: const ValueKey('song-replay-page'),
      appBar: AppBar(
        title: Text(
          _t(context, 'Play history', '再生履歴', zh: '播放历史', ko: '재생 기록'),
        ),
        centerTitle: true,
        actions: [
          if (overview?.isDemo == true)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(_t(context, 'Sample', 'サンプル', zh: '示例', ko: '예시')),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, bounds) {
            const outerPadding = 16.0;
            const columnGap = 28.0;
            // Fit actual available width rather than platform or device type.
            // Extremely large text gets the full-width, single-column layout.
            final window = MediaQuery.sizeOf(context);
            final wide =
                bounds.maxWidth >= 1000 &&
                window.width > window.height &&
                MediaQuery.textScalerOf(context).scale(16) <= 22;
            final pageWidth = math.min(bounds.maxWidth, wide ? 1140.0 : 760.0);
            final bodyWidth = math.max(0.0, pageWidth - outerPadding * 2);
            final chartWidth = wide
                ? ((bodyWidth - columnGap) * .55).floorToDouble()
                : bodyWidth;
            final listWidth = wide
                ? bodyWidth - columnGap - chartWidth
                : bodyWidth;
            final month = _period == _ReplayPeriod.month
                ? _monthSections(context, history, periodStart, exact, observed)
                : null;
            final chart =
                month?.$1 ??
                _bars(
                  context,
                  history,
                  _period == _ReplayPeriod.year
                      ? List.generate(12, (i) => DateTime(effectiveYear, i + 1))
                      : List.generate(
                          now.year - lowerYear + 1,
                          (i) => DateTime(lowerYear + i),
                        ),
                  annual: _period == _ReplayPeriod.all,
                  trackId: track.id,
                  plotHeight: wide ? 128 : 91,
                );
            final records = <Widget>[
              if (pendingWithoutDates)
                const _SkeletonRows(count: 2)
              else if (month != null) ...[
                if (!wide) const Divider(height: 14),
                if (wide)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      _t(
                        context,
                        'Selected day',
                        '選んだ日の記録',
                        zh: '所选日期的记录',
                        ko: '선택한 날의 기록',
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                month.$2,
              ] else
                ..._timeline(
                  context,
                  exact,
                  annual: _period == _ReplayPeriod.all,
                  leadingDivider: !wide,
                ),
              if (uncertain.isNotEmpty ||
                  observed.isNotEmpty ||
                  (track.playCount > 0 && exact.isEmpty))
                _undated(context, uncertain, observed),
            ];
            final recordColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: records,
            );
            return Center(
              child: SizedBox(
                width: pageWidth,
                child: ListView(
                  key: const ValueKey('song-replay-page-scroll'),
                  padding: const EdgeInsets.fromLTRB(
                    outerPadding,
                    8,
                    outerPadding,
                    32,
                  ),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: wide ? 760 : bodyWidth,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox.square(
                                    dimension: 64,
                                    child: _TrackArtworkImage(
                                      track: track,
                                      artwork: artwork,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.title,
                                        style: theme.textTheme.titleLarge,
                                      ),
                                      Text(
                                        track.artist,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Divider(height: 20),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final scale =
                                    MediaQuery.textScalerOf(context).scale(16) /
                                    16;
                                final width =
                                    constraints.maxWidth >= 260 * scale
                                    ? (constraints.maxWidth - 16) / 2
                                    : constraints.maxWidth;
                                return Wrap(
                                  spacing: 16,
                                  runSpacing: 12,
                                  children: [
                                    SizedBox(
                                      width: width,
                                      child: _ReplayStat(
                                        label: outside
                                            ? _t(
                                                context,
                                                'Known total',
                                                '確認した累計',
                                                zh: '已知总计',
                                                ko: '확인된 누계',
                                              )
                                            : _t(
                                                context,
                                                'Lifetime',
                                                '累計',
                                                zh: '总计',
                                                ko: '누계',
                                              ),
                                        value: outside && track.playCount == 0
                                            ? _replayNotRecorded(context)
                                            : _playCountLabel(
                                                context,
                                                track.playCount,
                                              ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: width,
                                      child: _ReplayStat(
                                        label: _period == _ReplayPeriod.month
                                            ? _t(
                                                context,
                                                'Recorded plays this month',
                                                'この月の再生回数（記録分）',
                                                zh: '本月已记录播放次数',
                                                ko: '이번 달 기록된 재생 횟수',
                                              )
                                            : _t(
                                                context,
                                                'Dated plays',
                                                '日時がわかる記録',
                                                zh: '有日期的播放',
                                                ko: '날짜가 확인된 재생',
                                              ),
                                        value: pendingWithoutDates
                                            ? _t(
                                                context,
                                                'Loading…',
                                                '読み込み中…',
                                                zh: '加载中…',
                                                ko: '불러오는 중…',
                                              )
                                            : rangeCount == null
                                            ? _t(
                                                context,
                                                'Not recorded',
                                                '記録なし',
                                                zh: '无记录',
                                                ko: '기록 없음',
                                              )
                                            : _playCountLabel(
                                                context,
                                                rangeCount,
                                              ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            if (hasUnattributedPlays)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  _t(
                                    context,
                                    'Plays with an unclear recording are excluded.',
                                    '音源を特定できない再生は集計外',
                                    zh: '无法确认属于此曲目的播放未计入。',
                                    ko: '이 곡의 재생인지 확인할 수 없는 기록은 횟수에 포함하지 않아요.',
                                  ),
                                  key: const ValueKey(
                                    'song-replay-unattributed-note',
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: wide ? 560 : bodyWidth,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SegmentedButton<_ReplayPeriod>(
                              key: const ValueKey('song-replay-period'),
                              direction:
                                  bodyWidth <
                                      260 *
                                          (MediaQuery.textScalerOf(context)
                                                  .scale(16) /
                                              16)
                                  ? Axis.vertical
                                  : Axis.horizontal,
                              showSelectedIcon: false,
                              segments: [
                                for (final period in _ReplayPeriod.values)
                                  ButtonSegment(
                                    value: period,
                                    label: Text(labels[period.index]),
                                  ),
                              ],
                              selected: {_period},
                              onSelectionChanged: (selection) => setState(() {
                                _period = selection.single;
                                _day = null;
                                _recordPage = 0;
                              }),
                            ),
                            if (_period != _ReplayPeriod.all) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  IconButton(
                                    tooltip: _t(
                                      context,
                                      'Previous period',
                                      '前の期間',
                                      zh: '上一个期间',
                                      ko: '이전 기간',
                                    ),
                                    onPressed: !canMove(-1)
                                        ? null
                                        : () => setState(() {
                                            _anchor = offset(-1);
                                            _day = null;
                                            _recordPage = 0;
                                          }),
                                    icon: const Icon(Icons.chevron_left),
                                  ),
                                  Expanded(
                                    child: TextButton(
                                      key: const ValueKey(
                                        'song-replay-period-heading',
                                      ),
                                      onPressed: () => _choosePeriod(
                                        periodStart,
                                        lowerYear,
                                        now,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              _period == _ReplayPeriod.year
                                                  ? DateFormat.y(locale)
                                                        .format(periodStart)
                                                  : local.formatMonthYear(
                                                      periodStart,
                                                    ),
                                              textAlign: TextAlign.center,
                                              style: theme.textTheme.titleLarge,
                                            ),
                                          ),
                                          const SizedBox(width: 3),
                                          const Icon(
                                            Icons.keyboard_arrow_down_rounded,
                                            size: 18,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: _t(
                                      context,
                                      'Next period',
                                      '次の期間',
                                      zh: '下一个期间',
                                      ko: '다음 기간',
                                    ),
                                    onPressed: !canMove(1)
                                        ? null
                                        : () => setState(() {
                                            _anchor = offset(1);
                                            _day = null;
                                            _recordPage = 0;
                                          }),
                                    icon: const Icon(Icons.chevron_right),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: wide ? 24 : 12),
                    // Keep the same subtree and reading order across reflows.
                    // The page has only one vertical scroll surface.
                    Wrap(
                      spacing: columnGap,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          key: const ValueKey('song-replay-chart-pane'),
                          width: chartWidth,
                          child: pendingWithoutDates
                              ? _LoadingSkeleton(
                                  label: _replayLoadingLabel(context),
                                  child: Stack(
                                    key: const ValueKey(
                                      'song-replay-page-loading',
                                    ),
                                    children: [
                                      // Reserve the same chart size while data arrives.
                                      IgnorePointer(
                                        child: Opacity(
                                          opacity: 0,
                                          child: chart,
                                        ),
                                      ),
                                      const Positioned.fill(
                                        child: Center(
                                          child: _SkeletonBlock(
                                            height: 64,
                                            width: double.infinity,
                                            radius: 8,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : chart,
                        ),
                        SizedBox(
                          key: const ValueKey('song-replay-record-pane'),
                          width: listWidth,
                          child: Material(
                            type: wide
                                ? MaterialType.card
                                : MaterialType.transparency,
                            color: wide
                                ? colors.surfaceContainerHighest.withValues(
                                    alpha: .28,
                                  )
                                : null,
                            shape: wide
                                ? RoundedRectangleBorder(
                                    side: BorderSide(
                                      color: colors.outlineVariant,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  )
                                : null,
                            child: Padding(
                              padding: wide
                                  ? const EdgeInsets.fromLTRB(16, 12, 16, 8)
                                  : EdgeInsets.zero,
                              child: recordColumn,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _bars(
    BuildContext context,
    SongReplayHistory history,
    List<DateTime> dates, {
    required bool annual,
    required String trackId,
    double plotHeight = 91,
  }) {
    final locale = _localeName(context);
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final format = annual ? DateFormat.y(locale) : DateFormat.M(locale);
    final bins = [
      for (final date in dates)
        (
          date,
          history.countFor(
            date,
            annual
                ? DateTime(date.year + 1)
                : DateTime(date.year, date.month + 1),
          ),
        ),
    ];
    final maxValue = bins.fold<int>(
      0,
      (max, entry) => math.max(max, entry.$2 ?? 0),
    );
    final peak =
        !annual &&
            maxValue > 0 &&
            bins.where((entry) => entry.$2 == maxValue).length == 1
        ? bins.firstWhere((entry) => entry.$2 == maxValue).$1
        : null;
    void drill(DateTime date) =>
        annual ? _openYear(date.year) : _openMonth(date);
    final now = DateTime.now();
    final latestMonth = DateTime(now.year, now.month);
    return _DetailedReplayMonthChart(
      key: ValueKey((trackId, annual, dates.first.year, dates.last.year)),
      builder: (selectedMonth, selectMonth) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (maxValue > 0)
                SizedBox(
                  width: math.max(
                    34.0,
                    MediaQuery.textScalerOf(context).scale(25),
                  ),
                  child: _ReplayChartGuide(
                    maximum: maxValue,
                    height: plotHeight,
                    labels: true,
                  ),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final labelStyle =
                        text.labelSmall ?? const TextStyle(fontSize: 11);
                    final scaler = MediaQuery.textScalerOf(context);
                    final direction = Directionality.of(context);
                    final meter = TextPainter(
                      textDirection: direction,
                      textScaler: scaler,
                      maxLines: 1,
                    );
                    var labelWidth = 0.0;
                    for (final date in dates) {
                      meter.text = TextSpan(
                        text: format.format(date),
                        style: labelStyle,
                      );
                      meter.layout();
                      labelWidth = math.max(labelWidth, meter.width);
                    }
                    meter.dispose();
                    final width = annual
                        ? math.max(
                            bounds.maxWidth,
                            dates.length.toDouble() *
                                math.max(54.0, labelWidth + 12),
                          )
                        : bounds.maxWidth;
                    final labelStep = ((labelWidth + 4) / (width / bins.length))
                        .ceil()
                        .clamp(1, bins.length);
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: width == bounds.maxWidth
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      child: SizedBox(
                        width: width,
                        child: Stack(
                          children: [
                            if (maxValue > 0)
                              Positioned(
                                left: 0,
                                right: 0,
                                top: 0,
                                child: IgnorePointer(
                                  child: _ReplayChartGuide(
                                    maximum: maxValue,
                                    height: plotHeight,
                                  ),
                                ),
                              ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final (index, (date, count))
                                    in bins.indexed)
                                  Expanded(
                                    child: _ReplayAnnualTooltip(
                                      enabled: annual,
                                      date: format.format(date),
                                      count: _replayBinCountLabel(
                                        context,
                                        count,
                                      ),
                                      child: Semantics(
                                        label: annual
                                            ? format.format(date)
                                            : MaterialLocalizations.of(context)
                                                  .formatMonthYear(date),
                                        selected: annual
                                            ? null
                                            : selectedMonth == date,
                                        value: _replayBinCountLabel(
                                          context,
                                          count,
                                        ),
                                        child: InkWell(
                                          key: ValueKey(
                                            _replayKey(
                                              annual ? 'year' : 'month',
                                              date,
                                            ),
                                          ),
                                          onTap:
                                              !annual &&
                                                  date.isAfter(latestMonth)
                                              ? null
                                              : annual
                                              ? () => drill(date)
                                              : () => selectMonth(date),
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),

                                          child: Column(
                                            children: [
                                              SizedBox(
                                                height:
                                                    plotHeight +
                                                    (annual
                                                        ? 0
                                                        : _ReplayPlotSelection
                                                              .markerHeight),
                                                child: _ReplayPlotSelection(
                                                  selected:
                                                      selectedMonth == date,
                                                  hasPlays: (count ?? 0) > 0,
                                                  reserveMarker: !annual,
                                                  child: Align(
                                                    alignment:
                                                        Alignment.bottomCenter,
                                                    child: FractionallySizedBox(
                                                      widthFactor: .63,
                                                      child: Container(
                                                        key: annual
                                                            ? null
                                                            : ValueKey(
                                                                _replayKey(
                                                                  'month-data-mark',
                                                                  date,
                                                                ),
                                                              ),
                                                        height: count == null
                                                            ? 1
                                                            : count == 0
                                                            ? 4
                                                            : (plotHeight - 1) *
                                                                  count /
                                                                  maxValue,
                                                        decoration: BoxDecoration(
                                                          color: count == null
                                                              ? selectedMonth ==
                                                                        date
                                                                    ? colors
                                                                          .onSurfaceVariant
                                                                    : colors
                                                                          .outlineVariant
                                                              : count == 0
                                                              ? colors
                                                                    .onSurfaceVariant
                                                              : peak == null ||
                                                                    peak == date
                                                              ? colors.primary
                                                              : colors.primary
                                                                    .withValues(
                                                                      alpha:
                                                                          .58,
                                                                    ),
                                                          borderRadius:
                                                              const BorderRadius.vertical(
                                                                top:
                                                                    Radius.circular(
                                                                      3,
                                                                    ),
                                                              ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              if (index % labelStep == 0)
                                                ExcludeSemantics(
                                                  child: Text(
                                                    format.format(date),
                                                    maxLines: 1,
                                                    style: labelStyle.copyWith(
                                                      color: peak == date
                                                          ? colors.primary
                                                          : colors
                                                                .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          if (!annual && selectedMonth != null)
            _ReplayMonthReadout(
              month: selectedMonth,
              count: bins.singleWhere((bin) => bin.$1 == selectedMonth).$2,
              onOpenMonth: () => _openMonth(selectedMonth),
            ),
          if (bins.any((bin) => bin.$2 == null))
            Text(
              _t(
                context,
                '— Not recorded',
                '— 記録なし',
                zh: '— 无记录',
                ko: '— 기록 없음',
              ),
              style: text.labelSmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          if (peak != null && selectedMonth == null)
            ListTile(
              key: const ValueKey('song-replay-peak'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.show_chart_rounded, color: colors.primary),
              title: Text(
                _t(
                  context,
                  'Most recorded plays',
                  'よく聴いた月（記録分）',
                  zh: '记录播放最多的月份',
                  ko: '기록상 가장 많이 들은 달',
                ),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(MaterialLocalizations.of(context).formatMonthYear(peak)),
                  _ReplayMonthCount(count: maxValue),
                ],
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openMonth(peak),
            ),
        ],
      ),
    );
  }

  (Widget, Widget) _monthSections(
    BuildContext context,
    SongReplayHistory history,
    DateTime month,
    List<SupplementalListeningEvent> exact,
    List<SupplementalListeningEvent> observed,
  ) {
    final locale = _localeName(context);
    final local = MaterialLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final datedDays = {for (final event in exact) event.playedAt.toLocal().day};
    final observedDays = {
      for (final event in observed) event.playedAt.toLocal().day,
    };
    final selectedDay =
        _day ??
        exact.lastOrNull?.playedAt.toLocal().day ??
        observed.lastOrNull?.playedAt.toLocal().day;
    final start = month.weekday - DateTime.monday;
    final length = DateUtils.getDaysInMonth(month.year, month.month);
    final rows = (start + length + 6) ~/ 7;
    final knownZero = {
      for (var day = 1; day <= length; day++)
        if (history.countFor(
              DateTime(month.year, month.month, day),
              DateTime(month.year, month.month, day + 1),
            ) ==
            0)
          day,
    };
    final note = _t(context, 'Observed day', '確認した日', zh: '确认日期', ko: '확인한 날');
    final played = _t(context, 'Play date', '再生日', zh: '播放日期', ko: '재생한 날');
    final unknown = _t(context, 'Not recorded', '記録なし', zh: '无记录', ko: '기록 없음');
    final selectedEntries = exact
        .where((event) => event.playedAt.toLocal().day == selectedDay)
        .toList(growable: false);
    final calendar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(
                  child: Text(
                    local.narrowWeekdays[(i + 1) % 7],
                    style: text.labelMedium,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: _dayCell(
                    context,
                    month,
                    row * 7 + column - start + 1,
                    length,
                    selectedDay,
                    datedDays,
                    observedDays,
                    knownZero,
                    played,
                    note,
                    unknown,
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 5,
          children: [
            _ReplayLegendDot(
              label: played,
              color: colors.primary,
              hollow: false,
            ),
            _ReplayLegendDot(
              label: note,
              color: colors.onSurfaceVariant,
              hollow: true,
            ),
          ],
        ),
      ],
    );
    final page = _pageFor(selectedEntries.length);
    final dayRecords = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selectedDay != null && selectedEntries.length != 1)
          Text(
            DateFormat.MMMEd(locale)
                .format(DateTime(month.year, month.month, selectedDay)),
            style: text.titleMedium,
          ),
        if (selectedEntries.isNotEmpty) ...[
          if (page.$2 > 1) _recordPager(context, page),
          for (final event
              in selectedEntries.reversed
                  .skip(page.$1 * _recordsPerPage)
                  .take(_recordsPerPage))
            _eventRow(context, event, showDate: selectedEntries.length == 1),
        ] else if (selectedDay != null && observedDays.contains(selectedDay))
          Text(
            _t(
              context,
              'Playback time unknown; this is the day it was observed.',
              '確認した日です。実際の再生日時は不明です。',
              zh: '此为确认日期，实际播放时间未知。',
              ko: '확인한 날이며 실제 재생 시각은 알 수 없습니다.',
            ),
          )
        else if (selectedDay != null && knownZero.contains(selectedDay))
          Text(
            _t(
              context,
              'No plays in the covered record.',
              '記録がある範囲で再生は0回です。',
              zh: '有记录的范围内播放了0次。',
              ko: '기록이 있는 범위에서 재생은 0회입니다.',
            ),
          )
        else
          Text(
            _t(
              context,
              'No dated plays recorded here.',
              '日時つきの再生記録はありません。',
              zh: '此处没有带日期的播放记录。',
              ko: '이 기간에는 날짜가 있는 재생 기록이 없습니다.',
            ),
          ),
      ],
    );
    return (calendar, dayRecords);
  }

  Widget _dayCell(
    BuildContext context,
    DateTime month,
    int day,
    int total,
    int? selected,
    Set<int> dated,
    Set<int> observed,
    Set<int> knownZero,
    String playedLabel,
    String observedLabel,
    String unknown,
  ) {
    final cellHeight = math.max(
      46.0,
      MediaQuery.textScalerOf(context).scale(18) + 18,
    );
    if (day < 1 || day > total) return SizedBox(height: cellHeight);
    final colors = Theme.of(context).colorScheme;
    final recorded = dated.contains(day);
    final seen = observed.contains(day);
    final active = selected == day;
    final date = DateTime(month.year, month.month, day);
    final locale = _localeName(context);
    return Semantics(
      button: true,
      selected: active,
      label: <String>[
        DateFormat.yMMMd(locale).format(date),
        if (recorded) playedLabel,
        if (seen) observedLabel,
        if (!recorded && !seen)
          knownZero.contains(day) ? _playCountLabel(context, 0) : unknown,
      ].join(' · '),
      child: SizedBox(
        height: cellHeight,
        child: InkWell(
          key: ValueKey(_replayKey('day', date)),
          onTap: () => setState(() {
            _anchor = month;
            _day = day;
            _recordPage = 0;
          }),
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: active
                    ? Border.all(color: colors.primary, width: 1.5)
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ExcludeSemantics(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        MaterialLocalizations.of(context).formatDecimal(day),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (recorded)
                        _ReplayDot(color: colors.primary, hollow: false),
                      if (recorded && seen) const SizedBox(width: 3),
                      if (seen)
                        _ReplayDot(
                          color: colors.onSurfaceVariant,
                          hollow: true,
                        ),
                      if (!recorded && !seen) const SizedBox(height: 7),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _timeline(
    BuildContext context,
    List<SupplementalListeningEvent> events, {
    required bool annual,
    required bool leadingDivider,
  }) {
    final locale = _localeName(context);
    final theme = Theme.of(context);
    final groups = <(int, int), List<SupplementalListeningEvent>>{};
    for (final event in events.reversed) {
      final date = event.playedAt.toLocal();
      (groups[(date.year, date.month)] ??= []).add(event);
    }
    // Keep full month counts but mount only one page of records at a time.
    final page = _pageFor(annual ? groups.length : events.length);
    final start = page.$1 * _recordsPerPage;
    final end = start + _recordsPerPage;
    final entries =
        <(MapEntry<(int, int), List<SupplementalListeningEvent>>, int, int)>[];
    var index = 0;
    for (final entry in groups.entries) {
      final length = annual ? 1 : entry.value.length;
      if (index + length > start && index < end) {
        entries.add((
          entry,
          annual ? 0 : math.max(0, start - index),
          annual ? 0 : math.min(length, end - index),
        ));
      }
      index += length;
      if (index >= end) break;
    }
    int? previousYear;
    return [
      if (leadingDivider) const Divider(),
      Text(
        _t(
          context,
          'Dated play records',
          '再生の記録（日時がわかるもの）',
          zh: '有日期的播放记录',
          ko: '날짜가 확인된 재생 기록',
        ),
        style: theme.textTheme.titleMedium,
      ),
      if (groups.isEmpty)
        Text(
          _t(
            context,
            'No dated plays recorded here.',
            '日時つきの再生記録はありません。',
            zh: '此处没有带日期的播放记录。',
            ko: '이 기간에는 날짜가 있는 재생 기록이 없습니다.',
          ),
        ),
      if (page.$2 > 1) _recordPager(context, page),
      for (final (entry, from, to) in entries)
        ...(() {
          final (year, month) = entry.key;
          final firstOfMonth = DateTime(year, month);
          final monthLabel = DateFormat.MMMM(locale).format(firstOfMonth);
          final showYear = annual && previousYear != year;
          final yearGap =
              showYear && previousYear != null && previousYear! - year > 1;
          previousYear = year;
          return [
            if (yearGap)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _t(
                    context,
                    'No dated records in between',
                    '間の年に日時つきの記録なし',
                    zh: '中间年份没有带日期的记录',
                    ko: '사이 연도에 날짜 기록 없음',
                  ),
                ),
              ),
            if (showYear)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  DateFormat.y(locale).format(firstOfMonth),
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.calendar_today_outlined,
                size: 17,
                color: theme.colorScheme.primary,
              ),
              title: Text(monthLabel, style: theme.textTheme.titleSmall),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ReplayMonthCount(count: entry.value.length),
                  if (annual)
                    Text(
                      _formatReplayDateTime(
                        context,
                        entry.value.first.playedAt,
                      ),
                    ),
                ],
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openMonth(firstOfMonth),
            ),
            if (!annual)
              for (var i = from; i < to; i++)
                _eventRow(context, entry.value[i]),
            const Divider(height: 12),
          ];
        })(),
    ];
  }

  (int, int) _pageFor(int length) {
    final count = math.max(
      1,
      (length + _recordsPerPage - 1) ~/ _recordsPerPage,
    );
    return (_recordPage.clamp(0, count - 1), count);
  }

  Widget _recordPager(BuildContext context, (int, int) page) {
    final (index, count) = page;
    final local = MaterialLocalizations.of(context);
    final current = local.formatDecimal(index + 1);
    final total = local.formatDecimal(count);
    return Row(
      key: const ValueKey('song-replay-record-pager'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: local.previousPageTooltip,
          onPressed: index <= 0
              ? null
              : () => setState(() => _recordPage = index - 1),
          icon: const Icon(Icons.chevron_left),
        ),
        Flexible(
          child: Text(
            _t(
              context,
              'Page $current of $total',
              '$current / $total ページ',
              zh: '第 $current / $total 页',
              ko: '$current / $total 페이지',
              template: "Page {0} of {1}",
              values: () => [current, total],
            ),
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          tooltip: local.nextPageTooltip,
          onPressed: index + 1 >= count
              ? null
              : () => setState(() => _recordPage = index + 1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  Widget _eventRow(
    BuildContext context,
    SupplementalListeningEvent event, {
    bool showDate = true,
  }) {
    final date = event.playedAt.toLocal();
    final local = MaterialLocalizations.of(context);
    final time = local.formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Padding(
      key: ValueKey(
        'song-replay-event-${event.playedAt.microsecondsSinceEpoch}',
      ),
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          if (showDate) ...[
            Expanded(
              child: Text(DateFormat.MMMEd(_localeName(context)).format(date)),
            ),
            const SizedBox(width: 7),
          ] else ...[
            Icon(
              Icons.schedule_outlined,
              size: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 7),
          ],
          Text(
            time,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _undated(
    BuildContext context,
    List<SongHistoryInterval> uncertain,
    List<SupplementalListeningEvent> observed,
  ) {
    final locale = _localeName(context);
    final date = DateFormat.yMMMd(locale);
    return ExpansionTile(
      key: const ValueKey('song-replay-undated'),
      tilePadding: EdgeInsets.zero,
      leading: const Icon(Icons.schedule_outlined),
      title: Text(
        _t(
          context,
          'Records without a precise play time',
          '日時が特定できない記録',
          zh: '无法确定时间的记录',
          ko: '재생 시각을 특정할 수 없는 기록',
        ),
      ),
      children: [
        for (final range in uncertain.reversed)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              [
                date.format(range.start.toLocal()),
                date.format(range.end.toLocal()),
              ].join(' – '),
            ),
            subtitle: Text(
              _t(
                context,
                'Undated plays within this range',
                'この期間内の再生（日時不明）',
                zh: '此期间内的播放（日期未知）',
                ko: '이 기간 내 재생 (시간 불명)',
              ),
            ),
            trailing: Text(_playCountLabel(context, range.undatedPlays)),
          ),
        for (final event in observed.reversed)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(date.format(event.playedAt.toLocal())),
            subtitle: Text(
              _t(
                context,
                'Observed on this day; playback time unknown',
                '確認した日（再生日時は不明）',
                zh: '确认日期，播放时间未知',
                ko: '확인한 날 (재생 시각 불명)',
              ),
            ),
          ),
        if (uncertain.isEmpty && observed.isEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              _t(
                context,
                'A lifetime count does not provide individual play dates.',
                '累計から個別の再生日時はわかりません。',
                zh: '累计次数无法确定单次播放日期。',
                ko: '누계로 개별 재생 날짜를 알 수 없습니다.',
              ),
            ),
          ),
      ],
    );
  }
}

String _replayKey(String type, DateTime date) => [
  'song-replay',
  type,
  date.year,
  if (type != 'year') date.month,
  if (type == 'day') date.day,
].join('-');

String _formatReplayDateTime(BuildContext context, DateTime time) {
  final date = time.toLocal();
  final label = DateFormat.MMMEd(_localeName(context)).format(date);
  final clock = MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return [label, clock].join(' · ');
}

class _ReplayAnnualTooltip extends StatelessWidget {
  const _ReplayAnnualTooltip({
    required this.enabled,
    required this.date,
    required this.count,
    required this.child,
  });

  final bool enabled;
  final String date;
  final String count;
  final Widget child;

  @override
  Widget build(BuildContext context) => enabled
      ? Tooltip(
          excludeFromSemantics: true,
          message: '$date · $count',
          child: child,
        )
      : child;
}

class _DetailedReplayMonthChart extends StatefulWidget {
  const _DetailedReplayMonthChart({super.key, required this.builder});
  final Widget Function(DateTime?, ValueChanged<DateTime>) builder;

  @override
  State<_DetailedReplayMonthChart> createState() =>
      _DetailedReplayMonthChartState();
}

class _DetailedReplayMonthChartState extends State<_DetailedReplayMonthChart> {
  DateTime? _selected;
  @override
  Widget build(BuildContext context) =>
      widget.builder(_selected, (date) => setState(() => _selected = date));
}

class _ReplayChartGuide extends StatelessWidget {
  const _ReplayChartGuide({
    required this.maximum,
    required this.height,
    this.labels = false,
  });
  final int maximum;
  final double height;
  final bool labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ticks = {0, if (maximum > 1) maximum ~/ 2, maximum};
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final value in ticks)
              Positioned(
                left: 0,
                right: labels ? 4 : 0,
                bottom: (height - 1) * value / maximum - (labels ? 4 : 0),
                child: labels
                    ? Text(
                        _numberFormat(context).format(value),
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : Divider(
                        height: 1,
                        color: theme.colorScheme.outlineVariant,
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReplayStat extends StatelessWidget {
  const _ReplayStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ReplayLegendDot extends StatelessWidget {
  const _ReplayLegendDot({
    required this.label,
    required this.color,
    required this.hollow,
  });
  final String label;
  final Color color;
  final bool hollow;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _ReplayDot(color: color, hollow: hollow),
      const SizedBox(width: 5),
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.labelSmall),
      ),
    ],
  );
}

class _ReplayDot extends StatelessWidget {
  const _ReplayDot({required this.color, required this.hollow});
  final Color color;
  final bool hollow;

  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: hollow ? null : color,
      border: hollow ? Border.all(color: color, width: 1.2) : null,
    ),
  );
}
