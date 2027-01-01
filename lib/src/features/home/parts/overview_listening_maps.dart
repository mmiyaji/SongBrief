part of '../home_screen.dart';

void _showListeningMapsDetailSheet(
  BuildContext context, {
  required LibraryOverview overview,
  required SnapshotHistory history,
  required bool snapshotRecordingEnabled,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _ListeningMapsDetailSheet(
      overview: overview,
      history: history,
      snapshotRecordingEnabled: snapshotRecordingEnabled,
    ),
  );
}

class _ListeningMapsDetailSheet extends StatelessWidget {
  const _ListeningMapsDetailSheet({
    required this.overview,
    required this.history,
    required this.snapshotRecordingEnabled,
  });

  final LibraryOverview overview;
  final SnapshotHistory history;
  final bool snapshotRecordingEnabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.9),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.scatter_plot_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _t(context, 'Listening maps', 'リスニングマップ'),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          snapshotRecordingEnabled
                              ? _t(
                                  context,
                                  'Inspect playback patterns by year, day, and genre',
                                  '発売年・日別・ジャンル別に再生傾向を確認',
                                )
                              : _t(
                                  context,
                                  'Inspect playback patterns by year and genre',
                                  '発売年・ジャンル別に再生傾向を確認',
                                ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _ReleaseYearPlayMapCard(overview: overview, expanded: true),
              const SizedBox(height: 14),
              _GenreStackedReleaseBarsCard(overview: overview),
              if (snapshotRecordingEnabled) ...[
                const SizedBox(height: 14),
                _ActivityHeatmapCard(
                  overview: overview,
                  history: history,
                  expanded: true,
                ),
              ],
              const SizedBox(height: 14),
              _DecadeMixCard(overview: overview),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewAnalyticsPanel extends StatelessWidget {
  const _OverviewAnalyticsPanel({
    required this.overview,
    required this.history,
    required this.snapshotRecordingEnabled,
    this.includeCalendar = true,
    this.historyPending = false,
  });

  final LibraryOverview overview;
  final SnapshotHistory history;
  final bool snapshotRecordingEnabled;
  final bool includeCalendar;
  final bool historyPending;

  @override
  Widget build(BuildContext context) {
    return GlassSurface.section(
      key: const ValueKey('overview-listening-maps'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PanelHeading(
            icon: Icons.scatter_plot_rounded,
            title: _t(context, 'Listening maps', 'リスニングマップ'),
            subtitle: snapshotRecordingEnabled
                ? _t(
                    context,
                    'Release-year concentration and daily play activity',
                    '発売年ごとの集中度と日別の再生活動',
                  )
                : _t(
                    context,
                    'Release-year concentration from the current library',
                    '現在のライブラリから発売年ごとの集中度を表示',
                  ),
            trailing: IconButton.filledTonal(
              onPressed: historyPending && snapshotRecordingEnabled
                  ? null
                  : () => _showListeningMapsDetailSheet(
                      context,
                      overview: overview,
                      history: history,
                      snapshotRecordingEnabled: snapshotRecordingEnabled,
                    ),
              icon: const Icon(Icons.open_in_full_rounded),
              tooltip: _t(context, 'Expand listening maps', 'リスニングマップを拡大'),
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final releaseCard = _ReleaseYearPlayMapCard(overview: overview);
              final heatmapCard = _ActivityHeatmapCard(
                overview: overview,
                history: history,
                historyPending: historyPending,
              );

              if (!snapshotRecordingEnabled || !includeCalendar) {
                return releaseCard;
              }

              // The calendar is much taller than the release-year chart, so
              // they stack even on wide screens; the calendar card lays its
              // grid and day details side by side instead.
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  releaseCard,
                  const SizedBox(height: 12),
                  heatmapCard,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

enum _ReleaseYearMetric {
  plays,
  tracks;

  double valueFor(_ReleaseYearBucket bucket) {
    return switch (this) {
      _ReleaseYearMetric.plays => bucket.playCount.toDouble(),
      _ReleaseYearMetric.tracks => bucket.trackCount.toDouble(),
    };
  }
}

class _ReleaseYearPlayMapCard extends StatefulWidget {
  const _ReleaseYearPlayMapCard({
    required this.overview,
    this.expanded = false,
  });

  final LibraryOverview overview;
  final bool expanded;

  @override
  State<_ReleaseYearPlayMapCard> createState() =>
      _ReleaseYearPlayMapCardState();
}

class _ReleaseYearPlayMapCardState extends State<_ReleaseYearPlayMapCard> {
  var _metric = _ReleaseYearMetric.plays;
  List<LibraryTrack>? _cachedTracks;
  List<_ReleaseYearBucket> _cachedBuckets = const [];

  List<_ReleaseYearBucket> _bucketsFor(List<LibraryTrack> tracks) {
    if (!identical(_cachedTracks, tracks)) {
      _cachedTracks = tracks;
      _cachedBuckets = _releaseYearBuckets(tracks);
    }
    return _cachedBuckets;
  }

  @override
  Widget build(BuildContext context) {
    final number = _numberFormat(context);
    final metric = widget.expanded ? _metric : _ReleaseYearMetric.plays;
    final buckets = _bucketsFor(widget.overview.tracks);
    final topBucket = buckets.isEmpty
        ? null
        : buckets.reduce(
            (current, next) => metric.valueFor(next) > metric.valueFor(current)
                ? next
                : current,
          );

    return _OverviewAnalysisCard(
      icon: Icons.timeline_rounded,
      title: _releaseYearMetricTitle(context, metric),
      subtitle: topBucket == null
          ? _t(
              context,
              'Release dates are not available yet.',
              '発売日の情報がまだありません。',
            )
          : _t(
              context,
              '${topBucket.year} has the highest concentration',
              '${topBucket.year}年の集中度が最も高いです',
              zh: '${topBucket.year} 年的集中度最高',
              ko: '${topBucket.year}년의 집중도가 가장 높습니다',
              template: "{0} has the highest concentration",
              values: () => [topBucket.year],
            ),
      child: buckets.isEmpty
          ? _AnalyticsEmptyState(
              label: _t(
                context,
                'Songs without release dates are excluded.',
                '発売日がない曲は集計対象外です。',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _InteractiveReleaseYearChart(
                  buckets: buckets,
                  metric: metric,
                  height: widget.expanded ? 250 : 190,
                  onOpenBucket: widget.expanded
                      ? (bucket) {
                          final tracks = _tracksByReleaseYear(
                            widget.overview,
                            bucket.year,
                          );
                          if (tracks.isEmpty) {
                            return;
                          }
                          _showTrackGroupSheet(
                            context,
                            title: bucket.year.toString(),
                            subtitle: _t(
                              context,
                              'Release-year songs',
                              '発売年の曲',
                            ),
                            icon: Icons.event_rounded,
                            tracks: tracks,
                          );
                        }
                      : null,
                ),
                if (widget.expanded) ...[
                  const SizedBox(height: 10),
                  _ReleaseYearMetricSelector(
                    metric: metric,
                    onChanged: (value) => setState(() {
                      _metric = value;
                    }),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _AnalysisPill(
                      label: _t(context, 'Years', '年数'),
                      value: number.format(buckets.length),
                    ),
                    if (topBucket != null)
                      _AnalysisPill(
                        label: _t(context, 'Top year', '最多年'),
                        value:
                            '${topBucket.year} / '
                            '${_releaseYearMetricValueLabel(context, metric, topBucket)}',
                      ),
                    _AnalysisPill(
                      label: metric == _ReleaseYearMetric.plays
                          ? _t(context, 'Avg / song', '曲平均')
                          : _t(context, 'Plays', '再生回数'),
                      value: topBucket == null
                          ? '0'
                          : metric == _ReleaseYearMetric.plays
                          ? _localizedFixed(context, topBucket.averagePlays, 1)
                          : number.format(topBucket.playCount),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _ReleaseYearMetricSelector extends StatelessWidget {
  const _ReleaseYearMetricSelector({
    required this.metric,
    required this.onChanged,
  });

  final _ReleaseYearMetric metric;
  final ValueChanged<_ReleaseYearMetric> onChanged;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: SegmentedButton<_ReleaseYearMetric>(
        showSelectedIcon: false,
        selected: {metric},
        onSelectionChanged: (values) => onChanged(values.first),
        segments: [
          ButtonSegment(
            value: _ReleaseYearMetric.plays,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(_t(context, 'Plays', '再生回数')),
          ),
          ButtonSegment(
            value: _ReleaseYearMetric.tracks,
            icon: const Icon(Icons.music_note_rounded),
            label: Text(_t(context, 'Tracks', '曲')),
          ),
        ],
      ),
    );
  }
}

String _releaseYearMetricTitle(
  BuildContext context,
  _ReleaseYearMetric metric,
) {
  return switch (metric) {
    _ReleaseYearMetric.plays => _t(
      context,
      'Release year x plays',
      '発売年 × 再生数',
    ),
    _ReleaseYearMetric.tracks => _t(
      context,
      'Release year x songs',
      '発売年 × 曲数',
    ),
  };
}

String _releaseYearMetricValueLabel(
  BuildContext context,
  _ReleaseYearMetric metric,
  _ReleaseYearBucket bucket,
) {
  return switch (metric) {
    _ReleaseYearMetric.plays => _playCountLabel(context, bucket.playCount),
    _ReleaseYearMetric.tracks => _trackCountLabel(context, bucket.trackCount),
  };
}

String _releaseYearMetricTooltip(
  BuildContext context,
  _ReleaseYearMetric metric,
  _ReleaseYearBucket bucket,
) {
  return switch (metric) {
    _ReleaseYearMetric.plays =>
      '${_playCountLabel(context, bucket.playCount)} / '
          '${_trackCountLabel(context, bucket.trackCount)}',
    _ReleaseYearMetric.tracks =>
      '${_trackCountLabel(context, bucket.trackCount)} / '
          '${_playCountLabel(context, bucket.playCount)}',
  };
}

String _releaseYearMetricDetail(
  BuildContext context,
  _ReleaseYearMetric metric,
  _ReleaseYearBucket bucket,
) {
  final base = _releaseYearMetricTooltip(context, metric, bucket);
  if (metric == _ReleaseYearMetric.tracks) {
    return base;
  }
  final averageLabel = _t(context, 'avg', '平均', zh: '平均', ko: '평균');
  return '$base / $averageLabel ${_localizedFixed(context, bucket.averagePlays, 1)}';
}

class _InteractiveReleaseYearChart extends StatefulWidget {
  const _InteractiveReleaseYearChart({
    required this.buckets,
    required this.metric,
    required this.height,
    this.onOpenBucket,
  });

  final List<_ReleaseYearBucket> buckets;
  final _ReleaseYearMetric metric;
  final double height;
  final ValueChanged<_ReleaseYearBucket>? onOpenBucket;

  @override
  State<_InteractiveReleaseYearChart> createState() =>
      _InteractiveReleaseYearChartState();
}

class _InteractiveReleaseYearChartState
    extends State<_InteractiveReleaseYearChart> {
  _ReleaseYearBucket? _selectedBucket;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final buckets = widget.buckets;
    final selectedBucket = _selectedBucket;
    final selectedIndex = selectedBucket == null
        ? -1
        : buckets.indexWhere((bucket) => bucket.year == selectedBucket.year);
    final maxMetricValue = buckets.fold<double>(
      1,
      (current, bucket) => math.max(current, widget.metric.valueFor(bucket)),
    );
    final maxY = maxMetricValue <= 1 ? 1.0 : maxMetricValue * 1.18;
    final minYear = buckets.first.year;
    final maxYear = buckets.last.year;
    final yearSpan = maxYear - minYear;
    final minX = (yearSpan == 0 ? minYear - 1 : minYear).toDouble();
    final maxX = (yearSpan == 0 ? maxYear + 1 : maxYear).toDouble();
    final spots = buckets
        .map(
          (bucket) =>
              FlSpot(bucket.year.toDouble(), widget.metric.valueFor(bucket)),
        )
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: widget.height,
          child: LineChart(
            LineChartData(
              minX: minX,
              maxX: maxX,
              minY: 0,
              maxY: maxY,
              clipData: const FlClipData.all(),
              borderData: FlBorderData(show: false),
              gridData: FlGridData(
                drawVerticalLine: yearSpan <= 16,
                verticalInterval: 1,
                getDrawingVerticalLine: (value) => FlLine(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.2,
                  ),
                  strokeWidth: 1,
                ),
                horizontalInterval: maxY / 3,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.42,
                  ),
                  strokeWidth: 1,
                ),
              ),
              titlesData: _releaseYearTitlesData(
                context: context,
                buckets: buckets,
                selectedIndex: selectedIndex,
                minYear: minYear,
                maxYear: maxYear,
              ),
              lineTouchData: LineTouchData(
                touchSpotThreshold: 18,
                touchCallback: (event, response) {
                  if (event is! FlTapUpEvent) {
                    return;
                  }
                  final spots = response?.lineBarSpots;
                  if (spots == null || spots.isEmpty) {
                    return;
                  }
                  final spot = spots.first;
                  if (spot.spotIndex >= buckets.length) {
                    return;
                  }
                  setState(() {
                    _selectedBucket = buckets[spot.spotIndex];
                  });
                },
                touchTooltipData: LineTouchTooltipData(
                  tooltipBorderRadius: BorderRadius.circular(10),
                  tooltipPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  tooltipMargin: 12,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipColor: (spot) => theme.colorScheme.inverseSurface,
                  getTooltipItems: (spots) => spots
                      .map((spot) {
                        final bucket = buckets[spot.spotIndex];
                        return LineTooltipItem(
                          '${bucket.year}\n'
                          '${_releaseYearMetricTooltip(context, widget.metric, bucket)}',
                          theme.textTheme.labelSmall!.copyWith(
                            color: theme.colorScheme.onInverseSurface,
                            fontWeight: FontWeight.w900,
                          ),
                        );
                      })
                      .toList(growable: false),
                ),
                getTouchedSpotIndicator: (barData, indicators) => indicators
                    .map(
                      (index) => TouchedSpotIndicatorData(
                        FlLine(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.42,
                          ),
                          strokeWidth: 2,
                        ),
                        FlDotData(
                          getDotPainter: (spot, percent, barData, index) =>
                              FlDotCirclePainter(
                                radius: 7,
                                color: theme.colorScheme.primary,
                                strokeWidth: 3,
                                strokeColor: theme.colorScheme.surface,
                              ),
                        ),
                      ),
                    )
                    .toList(growable: false),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  // Release year is a discrete bucket, not a continuous
                  // listening trend. Keep the time-scaled X axis and point
                  // interaction, but never interpolate between years.
                  isCurved: false,
                  color: Colors.transparent,
                  barWidth: 0,
                  showingIndicators: selectedIndex < 0
                      ? const []
                      : [selectedIndex],
                  belowBarData: BarAreaData(show: false),
                  dotData: FlDotData(
                    getDotPainter: (spot, percent, barData, index) {
                      return FlDotCirclePainter(
                        radius: index == selectedIndex ? 6 : 4.8,
                        color: theme.colorScheme.primary,
                        strokeWidth: 2,
                        strokeColor: theme.colorScheme.surface,
                      );
                    },
                  ),
                ),
              ],
            ),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          ),
        ),
        const SizedBox(height: 8),
        _ReleaseYearDataSelector(
          buckets: buckets,
          metric: widget.metric,
          selectedBucket: selectedBucket,
          onChanged: (bucket) {
            setState(() {
              _selectedBucket = bucket;
            });
          },
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: selectedBucket == null
              ? _AnalysisInlineTooltip(
                  key: const ValueKey('release-year-hint'),
                  icon: Icons.touch_app_rounded,
                  label: _t(context, 'Tap a year point', '年の点をタップ'),
                  value: _t(context, 'Show plays and song count', '再生数と曲数を表示'),
                )
              : _AnalysisInlineTooltip(
                  key: ValueKey(selectedBucket.year),
                  icon: Icons.info_outline_rounded,
                  label: selectedBucket.year.toString(),
                  value: _releaseYearMetricDetail(
                    context,
                    widget.metric,
                    selectedBucket,
                  ),
                  onTap: widget.onOpenBucket == null
                      ? null
                      : () => widget.onOpenBucket!(selectedBucket),
                ),
        ),
      ],
    );
  }
}

class _ReleaseYearDataSelector extends StatelessWidget {
  const _ReleaseYearDataSelector({
    required this.buckets,
    required this.metric,
    required this.selectedBucket,
    required this.onChanged,
  });

  final List<_ReleaseYearBucket> buckets;
  final _ReleaseYearMetric metric;
  final _ReleaseYearBucket? selectedBucket;
  final ValueChanged<_ReleaseYearBucket> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedIndex = selectedBucket == null
        ? -1
        : buckets.indexWhere((bucket) => bucket.year == selectedBucket!.year);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: PopupMenuButton<int>(
          key: const ValueKey('release-year-data-selector'),
          tooltip: _t(
            context,
            'Select year data',
            '年別データを選択',
            zh: '选择年份数据',
            ko: '연도 데이터 선택',
          ),
          initialValue: selectedIndex < 0 ? null : selectedIndex,
          constraints: const BoxConstraints(
            maxHeight: 360,
            minWidth: 220,
            maxWidth: 360,
          ),
          borderRadius: BorderRadius.circular(14),
          itemBuilder: (context) => [
            for (final entry in buckets.indexed)
              PopupMenuItem<int>(
                value: entry.$1,
                child: Text(
                  '${entry.$2.year} - ${_releaseYearMetricDetail(context, metric, entry.$2)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onSelected: (index) => onChanged(buckets[index]),
          child: SizedBox(
            height: kMinInteractiveDimension,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selectedBucket == null
                        ? _t(
                            context,
                            'Select year data',
                            '年別データを選択',
                            zh: '选择年份数据',
                            ko: '연도 데이터 선택',
                          )
                        : '${selectedBucket!.year} - ${_releaseYearMetricDetail(context, metric, selectedBucket!)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

FlTitlesData _releaseYearTitlesData({
  required BuildContext context,
  required List<_ReleaseYearBucket> buckets,
  required int selectedIndex,
  required int minYear,
  required int maxYear,
}) {
  final theme = Theme.of(context);
  final labelStyle = theme.textTheme.labelSmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
    fontWeight: FontWeight.w800,
  );
  final selectedYear = selectedIndex < 0 ? null : buckets[selectedIndex].year;
  Set<int>? visibleYears;
  double? visibleYearsAxisWidth;

  Widget bottomTitle(double value, TitleMeta meta) {
    final year = value.round();
    if ((value - year).abs() > 0.01 || year < minYear || year > maxYear) {
      return const SizedBox.shrink();
    }
    final axisWidth = meta.parentAxisSize;
    if (visibleYears == null || visibleYearsAxisWidth != axisWidth) {
      visibleYearsAxisWidth = axisWidth;
      visibleYears = _visibleReleaseYears(
        minYear: minYear,
        maxYear: maxYear,
        selectedYear: selectedYear,
        axisWidth: axisWidth,
        labelStyle: labelStyle,
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      );
    }
    if (!visibleYears!.contains(year)) {
      return const SizedBox.shrink();
    }
    return SideTitleWidget(
      meta: meta,
      space: 7,
      child: Text(year.toString(), style: labelStyle),
    );
  }

  Widget leftTitle(double value, TitleMeta meta) {
    if (value < 0) {
      return const SizedBox.shrink();
    }
    return SideTitleWidget(
      meta: meta,
      space: 7,
      child: Text(_compactNumber(context, value.round()), style: labelStyle),
    );
  }

  return FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles()),
    rightTitles: const AxisTitles(sideTitles: SideTitles()),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 30,
        interval: 1,
        getTitlesWidget: bottomTitle,
      ),
    ),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 38,
        maxIncluded: false,
        getTitlesWidget: leftTitle,
      ),
    ),
  );
}

/// Picks the release-year axis labels that fit [axisWidth] without touching.
///
/// The first and last years are always shown, the rest follow an even step,
/// and the selected year replaces any regular label it would collide with.
Set<int> _visibleReleaseYears({
  required int minYear,
  required int maxYear,
  required int? selectedYear,
  required double axisWidth,
  required TextStyle? labelStyle,
  required TextScaler textScaler,
  required ui.TextDirection textDirection,
}) {
  final labelPainter = TextPainter(
    text: TextSpan(text: '$minYear', style: labelStyle),
    textDirection: textDirection,
    textScaler: textScaler,
  );
  var widestLabel = 0.0;
  for (var year = minYear; year <= maxYear; year++) {
    labelPainter.text = TextSpan(text: '$year', style: labelStyle);
    labelPainter.layout();
    widestLabel = math.max(widestLabel, labelPainter.width);
  }
  labelPainter.dispose();
  final minLabelSpacing = widestLabel + 14;
  final span = maxYear - minYear;
  if (span <= 0) {
    return {minYear};
  }
  final pixelsPerYear = axisWidth / span;
  final minGap = pixelsPerYear <= 0
      ? span
      : math.max(1, (minLabelSpacing / pixelsPerYear).ceil());
  final years = <int>{minYear, maxYear};
  for (var year = minYear + minGap; maxYear - year >= minGap; year += minGap) {
    years.add(year);
  }
  if (selectedYear != null &&
      selectedYear >= minYear &&
      selectedYear <= maxYear &&
      !years.contains(selectedYear)) {
    final hitsEdge =
        selectedYear - minYear < minGap || maxYear - selectedYear < minGap;
    if (!hitsEdge) {
      years.removeWhere(
        (year) =>
            year != minYear &&
            year != maxYear &&
            (year - selectedYear).abs() < minGap,
      );
      years.add(selectedYear);
    }
  }
  return years;
}

enum _ActivityHeatmapView { calendar, weekdays, highlights }

// Populate the weak delta cache in small batches so neither the calendar nor
// the first switch to the overview compares an entire history in one
// synchronous build on the UI thread. The home screen keeps this running as
// soon as a loaded history exists; the calendar also waits on it. Newest
// intervals go first because the overview's trend and heatmap use them.
final _calendarHistoryReadyProvider = FutureProvider.autoDispose
    .family<void, SnapshotHistory>((ref, history) async {
      var cancelled = false;
      ref.onDispose(() => cancelled = true);
      await Future<void>.delayed(Duration.zero);
      final budget = Stopwatch()..start();
      for (var i = history.snapshots.length - 1; i >= 1; i--) {
        if (cancelled) return;
        listeningActivityDelta(
          previous: history.snapshots[i - 1],
          current: history.snapshots[i],
        );
        if (budget.elapsedMilliseconds >= 4) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
          budget.reset();
        }
      }
    });

class _ActivityHeatmapCard extends ConsumerStatefulWidget {
  const _ActivityHeatmapCard({
    required this.overview,
    required this.history,
    this.expanded = false,
    this.initialDay,
    this.initialMonth,
    this.initialMode = _ActivityCalendarMode.song,
    this.historyPending = false,
  });

  final LibraryOverview overview;
  final SnapshotHistory history;
  final bool expanded;
  final _ActivityHeatmapDay? initialDay;
  final DateTime? initialMonth;
  final _ActivityCalendarMode initialMode;
  final bool historyPending;

  @override
  ConsumerState<_ActivityHeatmapCard> createState() =>
      _ActivityHeatmapCardState();
}

class _ActivityHeatmapCardState extends ConsumerState<_ActivityHeatmapCard> {
  _ActivityHeatmapDay? _selectedDay;
  _ActivityHeatmapView _view = _ActivityHeatmapView.calendar;
  DateTime? _visibleMonth;
  _ActivityCalendarMode _mode = _ActivityCalendarMode.song;
  LibraryOverview? _cachedDaysOverview;
  SnapshotHistory? _cachedDaysHistory;
  List<SupplementalListeningEvent>? _cachedDaysEvents;
  List<_ActivityHeatmapDay>? _cachedDays;
  SnapshotHistory? _cachedProjectionHistory;
  List<SupplementalListeningEvent>? _cachedProjectionEvents;
  ListeningEventProjection? _cachedProjection;

  @override
  void initState() {
    super.initState();
    _selectedDay = widget.initialDay;
    _visibleMonth = widget.initialMonth;
    _mode = widget.initialMode;
  }

  void _selectDay(_ActivityHeatmapDay day) {
    setState(() {
      _selectedDay = day;
      _visibleMonth = DateTime(day.date.year, day.date.month);
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = _t(
      context,
      'Listening calendar',
      'リスニングカレンダー',
      zh: '收听日历',
      ko: '청취 달력',
    );
    final ready = widget.historyPending
        ? const AsyncLoading<void>()
        : ref.watch(_calendarHistoryReadyProvider(widget.history));
    if (ready.isLoading) {
      return _OverviewAnalysisCard(
        icon: Icons.grid_on_rounded,
        title: title,
        subtitle: '',
        child: _LoadingSkeleton(
          label: _listeningHistoryLoadingLabel(context),
          child: const _CalendarSkeleton(),
        ),
      );
    }
    if (ready.hasError) {
      return Center(
        child: IconButton(
          tooltip: _t(context, 'Retry', '再試行', zh: '重试', ko: '다시 시도'),
          icon: const Icon(Icons.refresh_rounded),
          onPressed: () =>
              ref.invalidate(_calendarHistoryReadyProvider(widget.history)),
        ),
      );
    }
    final supplementalEvents = widget.overview.isDemo
        ? const <SupplementalListeningEvent>[]
        : ref.watch(countedSupplementalEventsProvider);
    if (!identical(_cachedProjectionHistory, widget.history) ||
        !identical(_cachedProjectionEvents, supplementalEvents)) {
      _cachedProjectionHistory = widget.history;
      _cachedProjectionEvents = supplementalEvents;
      _cachedProjection = widget.overview.isDemo
          ? const ListeningEventProjection(uncoveredEvents: [], relocations: [])
          : projectListeningEvents(
              history: widget.history,
              events: supplementalEvents,
              dailyOnly: true,
            );
    }
    final projection = _cachedProjection!;
    if (!identical(_cachedDaysOverview, widget.overview) ||
        !identical(_cachedDaysHistory, widget.history) ||
        !identical(_cachedDaysEvents, supplementalEvents)) {
      _cachedDaysOverview = widget.overview;
      _cachedDaysHistory = widget.history;
      _cachedDaysEvents = supplementalEvents;
      _cachedDays = _activityHeatmapDays(
        overview: widget.overview,
        history: widget.history,
        supplementalEvents: projection.uncoveredEvents,
        relocations: projection.relocations,
      );
    }
    final days = _cachedDays!;
    final unplacedSupplementalTrackCount = widget.overview.isDemo
        ? 0
        : ref.watch(calendarUnplacedSupplementalTrackCountProvider);
    final summary = _activityHeatmapSummary(days);
    final sourceLabel = widget.history.snapshotCount >= 2
        ? _t(
            context,
            'Confirmed listening history',
            '確認済みの聴取履歴',
            zh: '已确认的收听记录',
            ko: '확인된 청취 기록',
          )
        : widget.overview.isDemo
        ? _t(context, 'Estimate', '推定', zh: '估算', ko: '추정')
        : days.any((day) => day.playCount > 0)
        ? _t(
            context,
            'Listening history from outside your library',
            'ライブラリ外の再生履歴',
            zh: '资料库外的播放记录',
            ko: '보관함 외 재생 기록',
          )
        : _t(
            context,
            'Daily records unavailable',
            '日別記録はまだありません',
            zh: '暂无每日记录',
            ko: '일별 기록이 없습니다',
          );
    final selectedDay =
        _validSelectedActivityDay(days, _selectedDay) ??
        _defaultSelectedActivityDay(days);
    final requestedMonth =
        _visibleMonth ?? DateTime(days.last.date.year, days.last.date.month);
    final minMonth = DateTime(days.first.date.year, days.first.date.month);
    final maxMonth = DateTime(days.last.date.year, days.last.date.month);
    final visibleMonth = requestedMonth.isBefore(minMonth)
        ? minMonth
        : requestedMonth.isAfter(maxMonth)
        ? maxMonth
        : requestedMonth;
    final calendarVisible =
        !widget.expanded || _view == _ActivityHeatmapView.calendar;

    return _OverviewAnalysisCard(
      icon: Icons.grid_on_rounded,
      title: title,
      subtitle: sourceLabel,
      trailing: widget.expanded
          ? null
          : IconButton(
              key: const ValueKey('activity-calendar-expand'),
              tooltip: _t(
                context,
                'Expand calendar',
                'カレンダーを拡大',
                zh: '展开日历',
                ko: '달력 확대',
              ),
              icon: const Icon(Icons.open_in_full_rounded),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (context) => SafeArea(
                  top: false,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.92,
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: IconButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                              tooltip: MaterialLocalizations.of(context)
                                  .closeButtonLabel,
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ),
                          _ActivityHeatmapCard(
                            overview: widget.overview,
                            history: widget.history,
                            expanded: true,
                            initialDay: selectedDay,
                            initialMonth: visibleMonth,
                            initialMode: _mode,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final chips = <Widget>[
            if (days.any((day) => day.possibleDelayedDuplicates > 0)) ...[
              Text(
                _t(
                  context,
                  'Some plays may be counted twice.',
                  '再生数に重複の可能性があります。',
                  zh: '播放次数可能存在重复计数。',
                  ko: '재생 횟수가 중복 집계되었을 수 있습니다.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
            ],
            if (widget.expanded) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final view in _ActivityHeatmapView.values)
                    ChoiceChip(
                      label: Text(_activityHeatmapViewLabel(context, view)),
                      selected: _view == view,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _view = view),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ];
          final view = AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: switch (widget.expanded
                ? _view
                : _ActivityHeatmapView.calendar) {
              _ActivityHeatmapView.calendar => _ActivityHeatmapCalendar(
                key: const ValueKey('activity-calendar'),
                days: days,
                overview: widget.overview,
                visibleMonth: visibleMonth,
                mode: _mode,
                onModeChanged: (value) => setState(() => _mode = value),
                onMonthChanged: (month) {
                  setState(() {
                    _visibleMonth = month;
                    final inMonth = days
                        .where(
                          (day) =>
                              day.date.year == month.year &&
                              day.date.month == month.month,
                        )
                        .toList();
                    if (inMonth.isNotEmpty) {
                      _selectedDay = _defaultSelectedActivityDay(inMonth);
                    }
                  });
                },
                selectedDay: selectedDay,
                onSelectDay: _selectDay,
              ),
              _ActivityHeatmapView.weekdays => _ActivityWeekdayRhythm(
                key: const ValueKey('activity-weekdays'),
                days: days,
              ),
              _ActivityHeatmapView.highlights => _ActivityHighlights(
                key: const ValueKey('activity-highlights'),
                summary: summary,
                days: days,
              ),
            },
          );
          final dayDetails = <Widget>[
            if (unplacedSupplementalTrackCount > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _t(
                    context,
                    '$unplacedSupplementalTrackCount ${unplacedSupplementalTrackCount == 1 ? 'song has no known date and isn’t' : 'songs have no known date and aren’t'} in the daily totals.',
                    '日付が不明な$unplacedSupplementalTrackCount曲は日別集計に含まれません。',
                    zh: '日期不明的 $unplacedSupplementalTrackCount 首歌曲不计入每日统计。',
                    ko: '날짜를 알 수 없는 $unplacedSupplementalTrackCount곡은 일별 합계에 포함되지 않아요.',
                    template: additionalPluralKey(
                      context,
                      unplacedSupplementalTrackCount,
                      '{0} song has no known date and is not in the daily totals.',
                      '{0} songs have no known date and are not in the daily totals.',
                    ),
                    values: () => [
                      _numberFormat(context)
                          .format(unplacedSupplementalTrackCount),
                    ],
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (calendarVisible) ...[
              _ActivityDaySelector(
                days: days,
                selectedDay: selectedDay,
                onSelectDay: _selectDay,
              ),
              const SizedBox(height: 10),
            ],
            if (selectedDay != null)
              _ActivityDayDetail(
                day: selectedDay,
                sourceLabel: sourceLabel,
                overview: widget.overview,
                mode: _mode,
              ),
            if (!calendarVisible) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _AnalysisPill(
                    label: _t(context, 'Active days', '再生日'),
                    value: _numberFormat(context).format(summary.activeDays),
                  ),
                  _AnalysisPill(
                    label: _t(context, 'Longest streak', '最長連続'),
                    value: _dayCountLabel(context, summary.longestStreak),
                  ),
                  if (summary.bestWeekday != null)
                    _AnalysisPill(
                      label: _t(context, 'Best weekday', 'よく聴く曜日'),
                      value: _weekdayLabel(context, summary.bestWeekday!),
                    ),
                ],
              ),
            ],
          ];
          // Wide screens put the grid and the selected day side by side so the
          // card is not one tall column with an empty half beside it.
          if (calendarVisible && constraints.maxWidth >= 640) {
            return Column(
              key: const ValueKey('activity-card-content'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...chips,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: view),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: dayDetails,
                      ),
                    ),
                  ],
                ),
              ],
            );
          }
          return Column(
            key: const ValueKey('activity-card-content'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...chips,
              view,
              const SizedBox(height: 12),
              ...dayDetails,
            ],
          );
        },
      ),
    );
  }
}

class _CalendarSkeleton extends StatelessWidget {
  const _CalendarSkeleton();

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final first = DateTime(today.year, today.month);
    final last = DateTime(today.year, today.month + 1, 0);
    final weeks = ((first.weekday % 7 + last.day) / 7).ceil();
    final calendar = Column(
      children: [
        const _SkeletonBlock(width: 110, height: 12),
        const SizedBox(height: 16),
        for (var week = 0; week < weeks; week++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (var day = 0; day < 7; day++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: AspectRatio(
                        aspectRatio: 1.2,
                        child: _SkeletonBlock(height: 0, radius: 6),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
    const details = _SkeletonRows(count: 2);
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 640
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: calendar),
                const SizedBox(width: 16),
                const Expanded(flex: 2, child: details),
              ],
            )
          : Column(children: [calendar, const SizedBox(height: 12), details]),
    );
  }
}

class _ActivityHeatmapCalendar extends StatelessWidget {
  const _ActivityHeatmapCalendar({
    super.key,
    required this.days,
    required this.overview,
    required this.visibleMonth,
    required this.mode,
    required this.onModeChanged,
    required this.onMonthChanged,
    required this.selectedDay,
    required this.onSelectDay,
  });

  final List<_ActivityHeatmapDay> days;
  final LibraryOverview overview;
  final DateTime visibleMonth;
  final _ActivityCalendarMode mode;
  final ValueChanged<_ActivityCalendarMode> onModeChanged;
  final ValueChanged<DateTime> onMonthChanged;
  final _ActivityHeatmapDay? selectedDay;
  final ValueChanged<_ActivityHeatmapDay> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = _localDateOnly(DateTime.now());
    final first = DateTime(visibleMonth.year, visibleMonth.month);
    final last = DateTime(first.year, first.month + 1, 0);
    final previous = DateTime(first.year, first.month - 1);
    final next = DateTime(first.year, first.month + 1);
    final firstAvailable = DateTime(
      days.first.date.year,
      days.first.date.month,
    );
    final lastAvailable = DateTime(days.last.date.year, days.last.date.month);
    final byDate = {for (final day in days) snapshotDateKey(day.date): day};
    final offset = first.weekday % 7;
    final rowCount = ((offset + last.day) / 7).ceil();
    final weeks = List.generate(
      rowCount,
      (week) => List<DateTime?>.generate(7, (column) {
        final day = week * 7 + column - offset + 1;
        return day < 1 || day > last.day
            ? null
            : DateTime(first.year, first.month, day);
      }),
    );
    // Week totals cover all seven days, including those that spill into the
    // neighbouring months, so partial rows at month edges stay comparable.
    final fullWeeks = List.generate(
      rowCount,
      (week) => List<DateTime>.generate(
        7,
        (column) =>
            DateTime(first.year, first.month, week * 7 + column - offset + 1),
      ),
    );
    final totals = fullWeeks
        .map(
          (week) => week.fold<int>(
            0,
            (total, date) =>
                total +
                (date.isAfter(today)
                    ? 0
                    : byDate[snapshotDateKey(date)]?.playCount ?? 0),
          ),
        )
        .toList();
    final maxTotal = totals.fold<int>(0, math.max);
    final hasAnyRecord = weeks
        .expand((week) => week)
        .whereType<DateTime>()
        .any((date) => byDate[snapshotDateKey(date)]?.hasRecord ?? false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (index, option) in _ActivityCalendarMode.values.indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: index == 0 ? 0 : 6),
                  child: _ActivityCalendarModeButton(
                    key: ValueKey('activity-calendar-mode-${option.name}'),
                    label: switch (option) {
                      _ActivityCalendarMode.song => _t(
                        context,
                        'Song',
                        '曲',
                        zh: '歌曲',
                        ko: '곡',
                      ),
                      _ActivityCalendarMode.album => _t(
                        context,
                        'Album',
                        'アルバム',
                        zh: '专辑',
                        ko: '앨범',
                      ),
                      _ActivityCalendarMode.artist => _t(
                        context,
                        'Artist',
                        'アーティスト',
                        zh: '艺人',
                        ko: '아티스트',
                      ),
                    },
                    selected: mode == option,
                    onPressed: () => onModeChanged(option),
                  ),
                ),
              ),
          ],
        ),
        // Always one line, so switching modes never shifts the calendar.
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            switch (mode) {
              _ActivityCalendarMode.song => _t(
                context,
                'Cover of the most-played song each day',
                'その日いちばん聴いた曲',
                zh: '当天播放最多的歌曲',
                ko: '그날 가장 많이 들은 곡',
              ),
              _ActivityCalendarMode.album => _t(
                context,
                'Cover of the most-played album each day',
                'その日いちばん聴いたアルバム',
                zh: '当天播放最多的专辑',
                ko: '그날 가장 많이 들은 앨범',
              ),
              _ActivityCalendarMode.artist => _t(
                context,
                'Top song of the most-played artist each day',
                'その日いちばん聴いたアーティストの代表曲',
                zh: '当天播放最多的艺人的代表歌曲',
                ko: '그날 가장 많이 들은 아티스트의 대표 곡',
              ),
            },
            key: const ValueKey('activity-calendar-mode-caption'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final todayLabel = _t(context, 'Today', '今日', zh: '今天', ko: '오늘');
            final todayPainter = TextPainter(
              text: TextSpan(
                text: todayLabel,
                style: theme.textTheme.labelLarge,
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout();
            final todayWidth = todayPainter.width;
            todayPainter.dispose();
            // Reserve space for both navigation arrows and a readable month.
            final inlineToday =
                constraints.maxWidth >=
                    math.max(
                      260,
                      2 * kMinInteractiveDimension + 8 + 80 + todayWidth + 36,
                    ) &&
                MediaQuery.textScalerOf(context).scale(1) < 1.5;
            // The arrows sit at both ends, matching the day selector below,
            // and Today travels with the month label in the centre.
            const arrowConstraints = BoxConstraints.tightFor(
              width: kMinInteractiveDimension,
              height: kMinInteractiveDimension,
            );
            final todayButton = TextButton(
              key: const ValueKey('activity-calendar-today'),
              onPressed: () => onSelectDay(days.last),
              child: Text(todayLabel),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      key: const ValueKey('activity-calendar-previous-month'),
                      constraints: arrowConstraints,
                      tooltip: _t(
                        context,
                        'Previous month',
                        '前の月',
                        zh: '上个月',
                        ko: '이전 달',
                      ),
                      onPressed: first.isAfter(firstAvailable)
                          ? () => onMonthChanged(previous)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                DateFormat.yMMMM(_localeName(context))
                                    .format(first),
                                key: const ValueKey(
                                  'activity-calendar-month-label',
                                ),
                                maxLines: 1,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                          if (inlineToday) ...[
                            const SizedBox(width: 6),
                            todayButton,
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      key: const ValueKey('activity-calendar-next-month'),
                      constraints: arrowConstraints,
                      tooltip: _t(
                        context,
                        'Next month',
                        '次の月',
                        zh: '下个月',
                        ko: '다음 달',
                      ),
                      onPressed: first.isBefore(lastAvailable)
                          ? () => onMonthChanged(next)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                if (!inlineToday)
                  Align(alignment: Alignment.centerRight, child: todayButton),
              ],
            );
          },
        ),
        Row(
          children: [
            for (final weekday in [
              DateTime.sunday,
              DateTime.monday,
              DateTime.tuesday,
              DateTime.wednesday,
              DateTime.thursday,
              DateTime.friday,
              DateTime.saturday,
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _weekdayShortLabel(context, weekday),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: _isWeekend(weekday)
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        for (var weekIndex = 0; weekIndex < weeks.length; weekIndex++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              key: ValueKey('activity-calendar-week-$weekIndex'),
              padding: const EdgeInsets.fromLTRB(5, 6, 5, 7),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.35,
                  ),
                ),
              ),
              child: Column(
                children: [
                  _DeferredCalendarWeek(
                    key: ValueKey((first, weekIndex)),
                    framesToWait: weekIndex + 1,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final date in weeks[weekIndex])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: date == null
                                  ? const SizedBox.shrink()
                                  : _ActivityCalendarDayCell(
                                      date: date,
                                      day: byDate[snapshotDateKey(date)],
                                      overview: overview,
                                      mode: mode,
                                      selected:
                                          selectedDay != null &&
                                          _sameLocalDate(
                                            date,
                                            selectedDay!.date,
                                          ),
                                      future: date.isAfter(today),
                                      onTap:
                                          byDate.containsKey(
                                                snapshotDateKey(date),
                                              ) &&
                                              !date.isAfter(today)
                                          ? () => onSelectDay(
                                              byDate[snapshotDateKey(date)]!,
                                            )
                                          : null,
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _ActivityCalendarWeekTotal(
                    total: totals[weekIndex],
                    maxTotal: maxTotal,
                    hasRecord: fullWeeks[weekIndex].any(
                      (date) =>
                          !date.isAfter(today) &&
                          (byDate[snapshotDateKey(date)]?.hasRecord ?? false),
                    ),
                    future: fullWeeks[weekIndex].every(
                      (date) => date.isAfter(today),
                    ),
                    // Only a week that has not ended yet is partial; past
                    // days without a record already show as "–".
                    incomplete: fullWeeks[weekIndex].any(
                      (date) => !date.isBefore(today),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (!hasAnyRecord)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              _t(
                context,
                'No daily records this month. New listening records will appear here.',
                'この月の日別記録はありません。記録がたまるとここに表示します。',
                zh: '本月暂无每日记录。新的收听记录将显示在这里。',
                ko: '이번 달 일별 기록이 없습니다. 새 청취 기록이 여기에 표시됩니다.',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

// The full month stays the same size while its rows are mounted one per
// frame. This avoids one frame building all day cells and artwork providers.
class _DeferredCalendarWeek extends StatefulWidget {
  const _DeferredCalendarWeek({
    required this.framesToWait,
    required this.child,
    super.key,
  });
  final int framesToWait;
  final Widget child;
  @override
  State<_DeferredCalendarWeek> createState() => _DeferredCalendarWeekState();
}

class _DeferredCalendarWeekState extends State<_DeferredCalendarWeek> {
  bool _ready = false;
  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    for (var i = 0; i < widget.framesToWait; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    // Mounting a week and resolving its artwork must not repaint the other
    // weeks or the chart above while the user is scrolling.
    child: _ready
        ? widget.child
        : LayoutBuilder(
            builder: (context, constraints) =>
                SizedBox(height: 24 + constraints.maxWidth / 7 - 4),
          ),
  );
}

class _ActivityCalendarModeButton extends StatelessWidget {
  const _ActivityCalendarModeButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: selected
              ? colors.primaryContainer
              : colors.surface.withValues(alpha: 0.25),
          foregroundColor: selected
              ? colors.onPrimaryContainer
              : colors.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(
            color: selected
                ? colors.primary.withValues(alpha: 0.45)
                : colors.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        // Scale down rather than wrap so all mode buttons keep one height.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

class _ActivityCalendarDayCell extends StatelessWidget {
  const _ActivityCalendarDayCell({
    required this.date,
    required this.day,
    required this.overview,
    required this.mode,
    required this.selected,
    required this.future,
    required this.onTap,
  });
  final DateTime date;
  final _ActivityHeatmapDay? day;
  final LibraryOverview overview;
  final _ActivityCalendarMode mode;
  final bool selected;
  final bool future;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Days before the ~12-week window have no data at all, which is not the
    // same as a recorded day without plays.
    final outsideRange = day == null && !future;
    final entry = day == null || future
        ? null
        : _activityCalendarEntry(day!, mode: mode, overview: overview);
    final status = future
        ? _t(context, 'Future day', '未来の日', zh: '未来日期', ko: '미래 날짜')
        : outsideRange
        ? _t(
            context,
            'Outside the record period',
            '記録期間外',
            zh: '不在记录期间内',
            ko: '기록 기간 외',
          )
        : day?.hasRecord == true
        ? _playCountLabel(context, day!.playCount)
        : _t(context, 'No record', '記録なし', zh: '无记录', ko: '기록 없음');
    final label =
        '${DateFormat.yMMMd(_localeName(context)).format(date)}: $status${entry == null ? '' : ', ${entry.label}, ${_playCountLabel(context, entry.playCount)}'}';
    return Semantics(
      key: ValueKey('activity-calendar-day-${snapshotDateKey(date)}'),
      container: true,
      button: onTap != null,
      enabled: onTap != null,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(6),
            child: Opacity(
              opacity: future || outsideRange ? 0.35 : 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 24,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${date.day}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: selected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                  AspectRatio(
                    aspectRatio: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant.withValues(
                                  alpha: 0.38,
                                ),
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(selected ? 2 : 1),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: entry != null
                              ? _ActivityCalendarArtwork(
                                  overview: overview,
                                  track: entry.track,
                                )
                              : ColoredBox(
                                  color: theme
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withValues(alpha: 0.22),
                                  child: Center(
                                    child: Text(
                                      future || outsideRange
                                          ? ''
                                          : day?.hasRecord == true &&
                                                day!.playCount == 0
                                          ? '0'
                                          : '–',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityCalendarWeekTotal extends StatelessWidget {
  const _ActivityCalendarWeekTotal({
    required this.total,
    required this.maxTotal,
    required this.hasRecord,
    required this.incomplete,
    required this.future,
  });
  final int total;
  final int maxTotal;
  final bool hasRecord;
  final bool incomplete;
  final bool future;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = future
        ? _t(context, 'Upcoming week', '今後の週', zh: '未来的一周', ko: '예정된 주')
        : !hasRecord
        ? _t(context, 'No record', '記録なし', zh: '无记录', ko: '기록 없음')
        : '${_playCountLabel(context, total)}${incomplete ? _t(context, ' (partial)', '（途中）', zh: '（部分）', ko: ' (일부)') : ''}';
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: LinearProgressIndicator(
        value: maxTotal == 0 ? 0 : total / maxTotal,
        minHeight: 6,
        color: theme.colorScheme.primary.withValues(
          alpha: incomplete ? 0.65 : 1,
        ),
        backgroundColor: theme.colorScheme.outlineVariant.withValues(
          alpha: 0.26,
        ),
        semanticsLabel: label,
      ),
    );
    final value = Text(
      future ? '$label —' : label,
      textAlign: TextAlign.right,
      style: theme.textTheme.labelSmall?.copyWith(
        color: incomplete || !hasRecord
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.primary,
        fontWeight: FontWeight.w800,
      ),
    );
    // No record and future are not zero plays; never draw a quantitative
    // baseline bar for an unknown or not-yet-observed week.
    if (future || !hasRecord) {
      return Semantics(label: label, excludeSemantics: true, child: value);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 240 ||
            MediaQuery.textScalerOf(context).scale(1) >= 1.5;
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [bar, const SizedBox(height: 4), value],
          );
        }
        return Row(
          children: [
            Expanded(child: bar),
            const SizedBox(width: 10),
            SizedBox(width: 88, child: value),
          ],
        );
      },
    );
  }
}

/// Library tracks that may hold artwork for a recorded song. Recorded ids can
/// point at a duplicate without artwork (snapshots merge same-name copies) or
/// go stale when the Music library reassigns persistent ids, so the same song
/// by title, artist and album is tried after the recorded id.
List<LibraryTrack> _libraryTracksForDelta(
  LibraryOverview overview,
  TrackCounterDelta delta,
) {
  String normalize(String value) => value.trim().toLowerCase();
  final title = normalize(delta.title);
  final album = normalize(delta.albumTitle);
  final byId = overview.trackById(delta.id);
  return [
    ?byId,
    for (final track in overview.tracksForArtist(delta.artist))
      if (track.id != delta.id &&
          normalize(track.title) == title &&
          normalize(track.albumTitle) == album)
        track,
  ];
}

/// The library track for a delta. Its ID can belong to another device's copy
/// of the song, so fall back to matching metadata.
LibraryTrack? _libraryTrackForDelta(
  LibraryOverview overview,
  TrackCounterDelta delta,
) {
  final candidates = _libraryTracksForDelta(overview, delta);
  return candidates.isEmpty ? null : candidates.first;
}

class _ActivityCalendarArtwork extends ConsumerWidget {
  const _ActivityCalendarArtwork({required this.overview, required this.track});
  final LibraryOverview overview;
  final TrackCounterDelta track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final candidates = _libraryTracksForDelta(overview, track);
    Uint8List? bytes;
    for (final id in [
      if (candidates.isEmpty) track.id,
      for (final candidate in candidates) candidate.id,
    ]) {
      final artwork = ref.watch(trackArtworkProvider(id));
      bytes = artwork.asData?.value;
      // Move to the next copy only once this one is known to have no artwork.
      if (bytes != null || artwork.isLoading) break;
    }
    final asset = candidates.firstOrNull?.artworkAsset;
    final colors = Theme.of(context).colorScheme;
    Widget fallback() => ColoredBox(
      color: colors.primaryContainer.withValues(alpha: 0.3),
      child: Center(
        child: Icon(
          Icons.album_outlined,
          color: colors.onSurfaceVariant,
          size: 20,
        ),
      ),
    );
    if (bytes != null) {
      return Image.memory(
        bytes,
        cacheWidth: 256,
        cacheHeight: 256,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    if (asset != null) {
      return Image.asset(
        asset,
        cacheWidth: 256,
        cacheHeight: 256,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    return fallback();
  }
}

class _ActivityDaySelector extends StatelessWidget {
  const _ActivityDaySelector({
    required this.days,
    required this.selectedDay,
    required this.onSelectDay,
  });

  final List<_ActivityHeatmapDay> days;
  final _ActivityHeatmapDay? selectedDay;
  final ValueChanged<_ActivityHeatmapDay> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedIndex = selectedDay == null
        ? -1
        : days.indexWhere((day) => _sameActivityDate(day, selectedDay));
    return Row(
      children: [
        IconButton(
          constraints: const BoxConstraints.tightFor(
            width: kMinInteractiveDimension,
            height: kMinInteractiveDimension,
          ),
          onPressed: selectedIndex > 0
              ? () => onSelectDay(days[selectedIndex - 1])
              : null,
          icon: const Icon(Icons.chevron_left_rounded),
          tooltip: _t(context, 'Previous day', '前の日', zh: '前一天', ko: '이전 날'),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.32,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: PopupMenuButton<int>(
                key: const ValueKey('activity-day-selector'),
                tooltip: _t(
                  context,
                  'Select day',
                  '日付を選択',
                  zh: '选择日期',
                  ko: '날짜 선택',
                ),
                initialValue: selectedIndex < 0 ? null : selectedIndex,
                constraints: const BoxConstraints(
                  maxHeight: 360,
                  minWidth: 220,
                  maxWidth: 360,
                ),
                borderRadius: BorderRadius.circular(14),
                itemBuilder: (context) => [
                  for (final entry in days.indexed)
                    PopupMenuItem<int>(
                      value: entry.$1,
                      child: Text(
                        _activityDaySelectorLabel(context, entry.$2),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onSelected: (index) => onSelectDay(days[index]),
                child: SizedBox(
                  height: kMinInteractiveDimension,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          selectedDay == null
                              ? _t(
                                  context,
                                  'Select day',
                                  '日付を選択',
                                  zh: '选择日期',
                                  ko: '날짜 선택',
                                )
                              : _activityDaySelectorLabel(
                                  context,
                                  selectedDay!,
                                ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          constraints: const BoxConstraints.tightFor(
            width: kMinInteractiveDimension,
            height: kMinInteractiveDimension,
          ),
          onPressed: selectedIndex >= 0 && selectedIndex < days.length - 1
              ? () => onSelectDay(days[selectedIndex + 1])
              : null,
          icon: const Icon(Icons.chevron_right_rounded),
          tooltip: _t(context, 'Next day', '次の日', zh: '后一天', ko: '다음 날'),
        ),
      ],
    );
  }
}

String _activityDaySelectorLabel(
  BuildContext context,
  _ActivityHeatmapDay day,
) {
  return '${DateFormat.yMMMd(_localeName(context)).format(day.date)} - '
      '${day.hasRecord ? _playCountLabel(context, day.playCount) : _t(context, 'No record', '記録なし', zh: '无记录', ko: '기록 없음')}';
}

class _ActivityWeekdayHeader extends StatelessWidget {
  const _ActivityWeekdayHeader({required this.weekday});

  final int weekday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          _isWeekend(weekday)
              ? Icons.weekend_rounded
              : Icons.calendar_today_rounded,
          color: _isWeekend(weekday)
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
          size: 14,
        ),
        const SizedBox(width: 4),
        Text(
          _weekdayLabel(context, weekday),
          style: theme.textTheme.labelMedium?.copyWith(
            color: _isWeekend(weekday)
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}

class _ActivityWeekdayRhythm extends StatelessWidget {
  const _ActivityWeekdayRhythm({super.key, required this.days});

  final List<_ActivityHeatmapDay> days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = _weekdayActivityValues(days);
    final maxValue = values.fold<int>(
      1,
      (current, value) => math.max(current, value.playCount),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final value in values)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  child: _ActivityWeekdayHeader(weekday: value.weekday),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 12,
                      value: value.playCount / maxValue,
                      backgroundColor: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.52),
                      color: Color.lerp(
                        theme.colorScheme.secondary,
                        theme.colorScheme.primary,
                        value.playCount / maxValue,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 72,
                  child: Text(
                    _playCountLabel(context, value.playCount),
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ActivityDayDetail extends StatelessWidget {
  const _ActivityDayDetail({
    required this.day,
    required this.sourceLabel,
    required this.overview,
    required this.mode,
  });

  final _ActivityHeatmapDay day;
  final String sourceLabel;
  final LibraryOverview overview;
  final _ActivityCalendarMode mode;

  static const _previewCount = 3;

  void _showAllTracks(BuildContext context) {
    final date = DateFormat.yMMMd(_localeName(context)).format(day.date);
    _showSongListSheet(
      context,
      title: _t(
        context,
        'Songs on $date',
        '$dateの曲',
        zh: '$date的歌曲',
        ko: '$date의 곡',
        template: "Songs on {0}",
        values: () => [date],
      ),
      itemCount: day.trackDeltas.length,
      itemBuilder: (context, index) => _ActivityDayTrackRow(
        delta: day.trackDeltas[index],
        overview: overview,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tracks = day.trackDeltas;
    final winner = _activityCalendarEntry(day, mode: mode, overview: overview);
    final recordLabel = !day.hasRecord
        ? _t(context, 'No daily record', '日別記録なし', zh: '无每日记录', ko: '일별 기록 없음')
        : day.estimated
        ? _t(context, 'Estimate', '推定', zh: '估算', ko: '추정')
        : sourceLabel;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.16),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  Icons.event_available_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                Text(
                  _t(context, 'Selected day', '選択中の日', zh: '所选日期', ko: '선택한 날'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  day.hasRecord
                      ? _playCountLabel(context, day.playCount)
                      : _t(
                          context,
                          'No record',
                          '記録なし',
                          zh: '无记录',
                          ko: '기록 없음',
                        ),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${DateFormat.yMMMd(_localeName(context)).format(day.date)}'
              ' (${_weekdayLabel(context, day.date.weekday)}) / $recordLabel',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (day.observationPlayCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                _t(
                  context,
                  'Includes at least ${day.observationPlayCount} ${day.observationPlayCount == 1 ? 'play' : 'plays'} with an unknown playback date.',
                  '再生日が不明な再生を${day.observationPlayCount}回以上含みます。',
                  zh: '包含至少 ${day.observationPlayCount} 次日期未知的播放。',
                  ko: '재생일을 알 수 없는 재생을 ${day.observationPlayCount}회 이상 포함해요.',
                  template:
                      "Includes at least {0} with an unknown playback date.",
                  values: () => [
                    _playCountLabel(context, day.observationPlayCount),
                  ],
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (winner != null) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                    dimension: 64,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _ActivityCalendarArtwork(
                        overview: overview,
                        track: winner.track,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          switch (mode) {
                            _ActivityCalendarMode.song => _t(
                              context,
                              'Top song',
                              'トップソング',
                              zh: '热门歌曲',
                              ko: '최다 재생 곡',
                            ),
                            _ActivityCalendarMode.album => _t(
                              context,
                              'Top album',
                              'トップアルバム',
                              zh: '热门专辑',
                              ko: '최다 재생 앨범',
                            ),
                            _ActivityCalendarMode.artist => _t(
                              context,
                              'Top artist',
                              'トップアーティスト',
                              zh: '热门艺人',
                              ko: '최다 재생 아티스트',
                            ),
                          },
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          winner.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          switch (mode) {
                            _ActivityCalendarMode.song => winner.track.artist,
                            _ActivityCalendarMode.album =>
                              winner.track.albumArtist ??
                                  _libraryTracksForDelta(
                                    overview,
                                    winner.track,
                                  ).firstOrNull?.albumArtist ??
                                  winner.track.artist,
                            _ActivityCalendarMode.artist => winner.track.title,
                          },
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          _playCountLabel(context, winner.playCount),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            if (tracks.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final delta in tracks.take(_previewCount))
                _ActivityDayTrackRow(
                  delta: delta,
                  overview: overview,
                  compact: true,
                ),
              if (tracks.length > _previewCount)
                TextButton.icon(
                  onPressed: () => _showAllTracks(context),
                  icon: const Icon(Icons.list_rounded),
                  label: Text(_seeAllSongsLabel(context, tracks.length)),
                ),
            ] else ...[
              const SizedBox(height: 8),
              Text(
                _t(
                  context,
                  'Song detail is unavailable for this day.',
                  'この日の曲別詳細はありません。',
                  zh: '这一天没有歌曲详情。',
                  ko: '이 날의 곡 상세 정보가 없습니다.',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

void _showRecordedTrackDetails(
  BuildContext context,
  WidgetRef ref,
  LibraryOverview overview,
  TrackCounterDelta delta,
) {
  final exactLibraryTrack = overview.trackById(delta.id);
  if (exactLibraryTrack != null) {
    _showTrackDetailSheet(context, exactLibraryTrack);
    return;
  }
  final exactOutsideTrack = ref
      .read(countedOutsideTracksProvider)
      .where((track) => track.id == delta.id)
      .firstOrNull;
  if (exactOutsideTrack != null) {
    _showTrackDetailSheet(context, exactOutsideTrack, isSupplemental: true);
    return;
  }
  // A recorded delta has no catalog ID to verify a metadata-only match.
  // Show its recorded counts rather than another recording's lifetime counts.
  _showRecordedSongDetails(context, delta);
}

class _ActivityDayTrackRow extends ConsumerWidget {
  const _ActivityDayTrackRow({
    required this.delta,
    required this.overview,
    this.compact = false,
  });

  final TrackCounterDelta delta;
  final LibraryOverview overview;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _showRecordedTrackDetails(context, ref, overview, delta),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: compact ? 40 : kMinInteractiveDimension,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 4 : 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${delta.title} - ${delta.artist}',
                    maxLines: compact ? 1 : null,
                    overflow: compact ? TextOverflow.ellipsis : null,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '+${_numberFormat(context).format(delta.playDelta)}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityHighlights extends StatelessWidget {
  const _ActivityHighlights({
    super.key,
    required this.summary,
    required this.days,
  });

  final _ActivityHeatmapSummary summary;
  final List<_ActivityHeatmapDay> days;

  @override
  Widget build(BuildContext context) {
    final peakDay = summary.peakDay;
    final calmDays = days
        .where((day) => day.hasRecord && day.playCount == 0)
        .length;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _ActivityMetricTile(
          icon: Icons.local_fire_department_rounded,
          label: _t(context, 'Peak day', 'ピーク日'),
          value: peakDay == null
              ? '-'
              : DateFormat.MMMd(_localeName(context)).format(peakDay.date),
          detail: peakDay == null
              ? _t(context, 'No activity yet', 'まだ記録がありません')
              : _playCountLabel(context, peakDay.playCount),
        ),
        _ActivityMetricTile(
          icon: Icons.show_chart_rounded,
          label: _t(context, 'Current streak', '現在の連続'),
          value: _dayCountLabel(context, summary.currentStreak),
          detail: _t(
            context,
            'Consecutive active days ending today',
            '今日まで続いている再生日数',
          ),
        ),
        _ActivityMetricTile(
          icon: Icons.timeline_rounded,
          label: _t(context, 'Longest streak', '最長連続'),
          value: _dayCountLabel(context, summary.longestStreak),
          detail: _t(context, 'Best run in this range', 'この期間で最長の流れ'),
        ),
        _ActivityMetricTile(
          icon: Icons.nights_stay_rounded,
          label: _t(context, 'Quiet days', '静かな日'),
          value: _dayCountLabel(context, calmDays),
          detail: _t(context, 'Days without detected plays', '再生増加がない日'),
        ),
      ],
    );
  }
}

class _ActivityMetricTile extends StatelessWidget {
  const _ActivityMetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 180,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.34,
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.36),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: theme.colorScheme.primary, size: 20),
              const SizedBox(height: 8),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GenreStackedReleaseBarsCard extends StatelessWidget {
  const _GenreStackedReleaseBarsCard({required this.overview});

  final LibraryOverview overview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stacks = _genreYearStacks(overview.tracks);
    final colors = _analysisPalette(theme);
    final legendItems = _genreLegendItems(stacks);

    return _OverviewAnalysisCard(
      icon: Icons.stacked_bar_chart_rounded,
      title: _t(context, 'Genre stack by release year', '発売年別ジャンル積み上げ'),
      subtitle: _t(
        context,
        'Play counts split by the strongest genres',
        '再生数を主要ジャンル別に分解',
      ),
      child: stacks.isEmpty
          ? _AnalyticsEmptyState(
              label: _t(
                context,
                'Genre and release date metadata are required.',
                'ジャンルと発売日のメタデータが必要です。',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: legendItems.indexed
                      .map(
                        (item) => _LegendChip(
                          label: item.$2,
                          color: colors[item.$1 % colors.length],
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final chartWidth = math.max(
                      constraints.maxWidth,
                      stacks.length * 46.0,
                    );
                    return SizedBox(
                      height: 260,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: chartWidth,
                          child: _GenreStackedReleaseBarChart(
                            overview: overview,
                            stacks: stacks,
                            colors: colors,
                            legendItems: legendItems,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  key: const ValueKey('genre-year-data-selector'),
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: _t(
                      context,
                      'Open year data',
                      '年別データを開く',
                      zh: '打开年份数据',
                      ko: '연도 데이터 열기',
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  items: stacks.indexed
                      .map(
                        (entry) => DropdownMenuItem<int>(
                          value: entry.$1,
                          child: Text(
                            '${entry.$2.year} - '
                            '${_playCountLabel(context, entry.$2.playCount)}',
                          ),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (index) {
                    if (index == null) {
                      return;
                    }
                    _showGenreYearTracks(
                      context: context,
                      overview: overview,
                      stack: stacks[index],
                      segment: null,
                      legendItems: legendItems,
                    );
                  },
                ),
              ],
            ),
    );
  }
}

class _GenreStackedReleaseBarChart extends StatelessWidget {
  const _GenreStackedReleaseBarChart({
    required this.overview,
    required this.stacks,
    required this.colors,
    required this.legendItems,
  });

  final LibraryOverview overview;
  final List<_GenreYearStack> stacks;
  final List<Color> colors;
  final List<String> legendItems;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxPlays = stacks.fold<int>(
      1,
      (current, stack) => math.max(current, stack.playCount),
    );
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w800,
    );

    return BarChart(
      BarChartData(
        minY: 0,
        maxY: maxPlays * 1.15,
        alignment: BarChartAlignment.spaceAround,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: math.max(1, maxPlays / 3),
          getDrawingHorizontalLine: (value) => FlLine(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.36),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles()),
          rightTitles: const AxisTitles(sideTitles: SideTitles()),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final index = value.round();
                if ((value - index).abs() > 0.01 ||
                    index < 0 ||
                    index >= stacks.length) {
                  return const SizedBox.shrink();
                }
                final step = math.max(1, (stacks.length / 6).ceil());
                if (index != 0 &&
                    index != stacks.length - 1 &&
                    index % step != 0) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  space: 8,
                  child: Text(stacks[index].year.toString(), style: labelStyle),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 38,
              maxIncluded: false,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                space: 7,
                child: Text(
                  _compactNumber(context, value.round()),
                  style: labelStyle,
                ),
              ),
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchCallback: (event, response) {
            if (event is! FlTapUpEvent) {
              return;
            }
            final spot = response?.spot;
            if (spot == null ||
                spot.touchedBarGroupIndex < 0 ||
                spot.touchedBarGroupIndex >= stacks.length) {
              return;
            }
            final stack = stacks[spot.touchedBarGroupIndex];
            final segmentIndex = spot.touchedStackItemIndex;
            final segment =
                segmentIndex >= 0 && segmentIndex < stack.segments.length
                ? stack.segments[segmentIndex]
                : null;
            _showGenreYearTracks(
              context: context,
              overview: overview,
              stack: stack,
              segment: segment,
              legendItems: legendItems,
            );
          },
          touchTooltipData: BarTouchTooltipData(
            tooltipBorderRadius: BorderRadius.circular(10),
            tooltipPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            tooltipMargin: 12,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipColor: (group) => theme.colorScheme.inverseSurface,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final stack = stacks[group.x];
              return BarTooltipItem(
                '${stack.year}\n${_playCountLabel(context, stack.playCount)}',
                theme.textTheme.labelSmall!.copyWith(
                  color: theme.colorScheme.onInverseSurface,
                  fontWeight: FontWeight.w900,
                ),
              );
            },
          ),
        ),
        barGroups: stacks.indexed
            .map((entry) {
              final stack = entry.$2;
              var start = 0.0;
              final segments = stack.segments
                  .map((segment) {
                    final end = start + segment.playCount;
                    final color =
                        colors[math.max(0, legendItems.indexOf(segment.genre)) %
                            colors.length];
                    final item = BarChartRodStackItem(start, end, color);
                    start = end;
                    return item;
                  })
                  .toList(growable: false);

              return BarChartGroupData(
                x: entry.$1,
                barRods: [
                  BarChartRodData(
                    toY: stack.playCount.toDouble(),
                    width: 22,
                    borderRadius: BorderRadius.circular(8),
                    color: theme.colorScheme.surfaceContainerHighest,
                    rodStackItems: segments,
                  ),
                ],
              );
            })
            .toList(growable: false),
      ),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }
}

void _showGenreYearTracks({
  required BuildContext context,
  required LibraryOverview overview,
  required _GenreYearStack stack,
  required _GenreStackSegment? segment,
  required List<String> legendItems,
}) {
  final tracks = switch (segment?.genre) {
    null => _tracksByReleaseYear(overview, stack.year),
    'Other' => _tracksByReleaseYearExcludingGenres(
      overview,
      year: stack.year,
      excludedGenres: legendItems.where((genre) => genre != 'Other').toSet(),
    ),
    final genre => _tracksByReleaseYearAndGenre(
      overview,
      year: stack.year,
      genre: genre,
    ),
  };
  if (tracks.isEmpty) {
    return;
  }
  _showTrackGroupSheet(
    context,
    title: segment == null
        ? stack.year.toString()
        : '${stack.year} / ${segment.genre}',
    subtitle: _t(
      context,
      segment == null ? 'Release-year songs' : 'Release-year genre songs',
      segment == null ? '発売年の曲' : '発売年とジャンルの曲',
    ),
    icon: Icons.stacked_bar_chart_rounded,
    tracks: tracks,
  );
}

class _DecadeMixCard extends StatelessWidget {
  const _DecadeMixCard({required this.overview});

  final LibraryOverview overview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final buckets = _decadePlayBuckets(overview.tracks);
    final maxPlays = buckets.fold<int>(
      0,
      (current, bucket) => math.max(current, bucket.playCount),
    );

    return _OverviewAnalysisCard(
      icon: Icons.view_timeline_rounded,
      title: _t(context, 'Era mix', '年代ミックス'),
      subtitle: _t(
        context,
        'Which release decades dominate the library',
        'どの年代の曲がライブラリを占めているか',
      ),
      child: buckets.isEmpty
          ? _AnalyticsEmptyState(
              label: _t(
                context,
                'Release dates are not available yet.',
                '発売日の情報がまだありません。',
              ),
            )
          : Column(
              children: buckets
                  .map(
                    (bucket) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _DecadeMixRow(
                        bucket: bucket,
                        maxPlays: maxPlays,
                        color: Color.lerp(
                          theme.colorScheme.primary,
                          theme.colorScheme.tertiary,
                          buckets.length <= 1
                              ? 0
                              : buckets.indexOf(bucket) / (buckets.length - 1),
                        )!,
                        onTap: () {
                          final tracks = _tracksByDecade(
                            overview,
                            bucket.decade,
                          );
                          if (tracks.isEmpty) {
                            return;
                          }
                          _showTrackGroupSheet(
                            context,
                            title: bucket.label,
                            subtitle: _t(
                              context,
                              'Release decade songs',
                              '発売年代の曲',
                            ),
                            icon: Icons.view_timeline_rounded,
                            tracks: tracks,
                          );
                        },
                      ),
                    ),
                  )
                  .toList(),
            ),
    );
  }
}

class _DecadeMixRow extends StatelessWidget {
  const _DecadeMixRow({
    required this.bucket,
    required this.maxPlays,
    required this.color,
    this.onTap,
  });

  final _DecadePlayBucket bucket;
  final int maxPlays;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = maxPlays == 0 ? 0.0 : bucket.playCount / maxPlays;
    final content = Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(
            bucket.label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: ColoredBox(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.34),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: ratio.clamp(0.04, 1.0),
                  child: SizedBox(
                    height: 18,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: color),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 60,
          child: Text(
            _compactNumber(context, bucket.playCount),
            textAlign: TextAlign.right,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        if (onTap != null) ...[
          const SizedBox(width: 2),
          Icon(
            Icons.chevron_right_rounded,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ],
    );

    final wrapped = onTap == null
        ? content
        : Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: content,
              ),
            ),
          );

    return Tooltip(
      triggerMode: TooltipTriggerMode.tap,
      message:
          '${bucket.label}: ${_trackCountLabel(context, bucket.trackCount)} / '
          '${_playCountLabel(context, bucket.playCount)}',
      child: wrapped,
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.38),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewAnalysisCard extends StatelessWidget {
  const _OverviewAnalysisCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.36,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.38),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: theme.colorScheme.primary, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _AnalysisInlineTooltip extends StatelessWidget {
  const _AnalysisInlineTooltip({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(14);
    final textScaler = MediaQuery.textScalerOf(context);
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: radius,
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.16),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelPainter = TextPainter(
            text: TextSpan(
              text: label,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w900,
              ),
            ),
            textDirection: Directionality.of(context),
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          final labelWidth = labelPainter.width;
          labelPainter.dispose();
          // Long localized captions get their own row, rather than forcing the
          // adjacent value (or chevron) outside the viewport.
          final stack =
              textScaler.scale(1) > 1.3 ||
              labelWidth + 17 + 8 + 8 + 80 + (onTap == null ? 0 : 32) >
                  constraints.maxWidth;
          return stack
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 17, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            label,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        if (onTap != null) ...[
                          const SizedBox(width: 8),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 25, top: 4),
                      child: Text(
                        value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Icon(icon, size: 17, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (onTap != null) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                );
        },
      ),
    );

    final wrapped = onTap == null
        ? content
        : Material(
            color: Colors.transparent,
            borderRadius: radius,
            child: InkWell(borderRadius: radius, onTap: onTap, child: content),
          );

    return Padding(padding: const EdgeInsets.only(top: 8), child: wrapped);
  }
}

class _AnalysisPill extends StatelessWidget {
  const _AnalysisPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.16),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          '$label  $value',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _AnalyticsEmptyState extends StatelessWidget {
  const _AnalyticsEmptyState({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.32),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
