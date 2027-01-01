part of '../home_screen.dart';

class _OverviewSection extends ConsumerWidget {
  const _OverviewSection({required this.stats});

  final MusicStatsState stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _overviewPanelItems(
        context,
        stats: stats,
        countedOverview: ref.watch(countedListeningOverviewProvider),
        supplementalTracks: ref.watch(countedOutsideTracksProvider),
      ),
    );
  }
}

class _OverviewSliverSection extends ConsumerWidget {
  const _OverviewSliverSection({
    required this.stats,
    required this.horizontalPadding,
    required this.bottomPadding,
    required this.historyPending,
  });

  final MusicStatsState stats;
  final EdgeInsets horizontalPadding;
  final double bottomPadding;
  final bool historyPending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = _overviewPanelItems(
      context,
      stats: stats,
      countedOverview: historyPending
          ? stats.overview
          : ref.watch(countedListeningOverviewProvider),
      supplementalTracks: historyPending
          ? const []
          : ref.watch(countedOutsideTracksProvider),
      historyPending: historyPending,
    );

    return SliverPadding(
      padding: horizontalPadding.copyWith(top: 16, bottom: bottomPadding),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, index) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: items[index],
          ),
        ),
      ),
    );
  }
}

List<Widget> _overviewPanelItems(
  BuildContext context, {
  required MusicStatsState stats,
  required LibraryOverview countedOverview,
  required List<LibraryTrack> supplementalTracks,
  bool historyPending = false,
}) {
  final overview = stats.overview;
  final items = <Widget>[];

  void add(Widget child, {double spaceAfter = 14}) {
    items.add(
      Padding(
        padding: EdgeInsets.only(bottom: spaceAfter),
        child: child,
      ),
    );
  }

  if (!stats.authorizationStatus.canReadLibrary && !overview.isDemo) {
    add(_AuthorizationPanel(status: stats.authorizationStatus), spaceAfter: 16);
  }
  if (_labelsDemo(overview)) {
    add(const _DemoBanner(), spaceAfter: 16);
  }
  add(_OverviewPanel(overview: countedOverview, nativeOverview: overview));
  if (stats.snapshotRecordingEnabled) {
    add(
      _SnapshotStatusPanel(
        history: stats.snapshotHistory,
        overview: overview,
        isDemo: overview.isDemo,
        historyPending: historyPending,
      ),
    );
  }
  add(
    _SummaryGrid(
      overview: countedOverview,
      includesSupplemental: supplementalTracks.isNotEmpty,
    ),
  );
  add(
    _OverviewAnalyticsPanel(
      overview: overview,
      history: stats.snapshotHistory,
      snapshotRecordingEnabled: stats.snapshotRecordingEnabled,
      includeCalendar: false,
      historyPending: historyPending,
    ),
  );
  if (stats.snapshotRecordingEnabled) {
    add(
      GlassSurface.section(
        padding: const EdgeInsets.all(18),
        child: _ActivityHeatmapCard(
          overview: overview,
          history: stats.snapshotHistory,
          historyPending: historyPending,
        ),
      ),
    );
  }
  add(_SmartListsPanel(overview: overview));
  add(
    _OverviewBreakdownPanel(
      overview: countedOverview,
      nativeOverview: overview,
    ),
  );
  if (stats.snapshotRecordingEnabled) {
    add(
      _OverviewDisclosure(
        id: 'overview-recap-disclosure',
        icon: Icons.auto_awesome_rounded,
        title: _t(context, 'Recap highlights', 'リキャップ'),
        description: _t(
          context,
          'Monthly and yearly movement from daily listening records',
          '日々の聴取記録から月間・年間の動きを表示',
        ),
        child: _RecapHighlightsPanel(
          overview: overview,
          history: stats.snapshotHistory,
          historyPending: historyPending,
        ),
      ),
      spaceAfter: 0,
    );
  }
  add(
    _OverviewDisclosure(
      id: 'overview-collection-disclosure',
      icon: Icons.explore_rounded,
      title: _t(context, 'Taste and collection', '好みとコレクション'),
      description: _t(
        context,
        'Rediscovery, listening range, and album completion for library tracks',
        '登録曲の再発見・聴取幅・アルバム制覇率を表示',
        zh: '显示媒体库歌曲的再发现、收听范围和专辑完成率',
        ko: '보관함 곡의 재발견, 청취 범위 및 앨범 완주율을 표시합니다.',
      ),
      child: _TasteAndCollectionPanel(overview: overview),
    ),
    spaceAfter: 0,
  );
  add(
    _OverviewDisclosure(
      id: 'overview-insights-disclosure',
      icon: Icons.insights_rounded,
      title: _t(context, 'Listening insights', 'リスニング洞察'),
      description: _t(
        context,
        'Lifetime listening trends; unplayed and cloud counts use library tracks.',
        '累計の聴取傾向を表示します。未再生・クラウド項目は登録曲が対象です。',
        zh: '显示累计收听趋势；未播放和云端项目仅统计媒体库歌曲。',
        ko: '누적 청취 경향을 표시합니다. 미재생 및 클라우드 항목은 보관함 곡을 집계합니다.',
      ),
      child: _OverviewInsightPanel(
        overview: countedOverview,
        nativeOverview: overview,
      ),
    ),
  );
  add(
    AdBannerSlot(
      key: const ValueKey('overview-ad-slot'),
      placement: _t(context, 'Overview', '概要'),
    ),
    spaceAfter: 0,
  );
  return items;
}

class _OverviewDisclosure extends StatelessWidget {
  const _OverviewDisclosure({
    required this.id,
    required this.icon,
    required this.title,
    required this.description,
    required this.child,
  });

  final String id;
  final IconData icon;
  final String title;
  final String description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final divider = Border(
      top: BorderSide(color: theme.colorScheme.outlineVariant),
    );
    return ExpansionTile(
      key: PageStorageKey<String>(id),
      shape: divider,
      collapsedShape: divider,
      tilePadding: EdgeInsets.symmetric(
        horizontal: _phoneGutter(context, 18, compact: 0),
      ),
      childrenPadding: EdgeInsets.fromLTRB(
        _phoneGutter(context, 18, compact: 0),
        0,
        _phoneGutter(context, 18, compact: 0),
        16,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      leading: Icon(icon, size: 20, color: theme.colorScheme.primary),
      title: Text(title, style: theme.textTheme.titleMedium),
      children: [
        Text(
          description,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        child,
      ],
    );
  }
}

class _OverviewPanel extends StatelessWidget {
  const _OverviewPanel({required this.overview, required this.nativeOverview});

  final LibraryOverview overview;
  final LibraryOverview nativeOverview;

  @override
  Widget build(BuildContext context) {
    final number = _numberFormat(context);
    final skipRate = nativeOverview.totalPlayCount == 0
        ? 0.0
        : nativeOverview.totalSkipCount / nativeOverview.totalPlayCount * 100;

    return GlassSurface.section(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final signalTiles = _OverviewSignals(
            hours: _hoursLabel(context, overview.totalListeningSeconds),
            skips: number.format(nativeOverview.totalSkipCount),
            skipRate: _localizedPercent(context, skipRate),
          );

          if (constraints.maxWidth >= 640) {
            final signalWidth = (constraints.maxWidth * 0.4)
                .clamp(320.0, 360.0)
                .toDouble();
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _OverviewMain(
                    overview: overview,
                    nativeOverview: nativeOverview,
                  ),
                ),
                const SizedBox(width: 20),
                SizedBox(width: signalWidth, child: signalTiles),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _OverviewMain(overview: overview, nativeOverview: nativeOverview),
              const SizedBox(height: 18),
              signalTiles,
            ],
          );
        },
      ),
    );
  }
}

class _OverviewMain extends StatelessWidget {
  const _OverviewMain({required this.overview, required this.nativeOverview});

  final LibraryOverview overview;
  final LibraryOverview nativeOverview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = _numberFormat(context);
    final topTrack = overview.trackById(
      overview.topTracks.firstOrNull?.representativeTrackId,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _t(context, 'Total Plays', '総再生回数'),
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            number.format(overview.totalPlayCount),
            key: const ValueKey('overview-total-play-count'),
            style: theme.textTheme.headlineLarge?.copyWith(
              fontSize: 64,
              height: 0.94,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '${_trackCountLabel(context, overview.totalTracks)} ・ '
          '${_artistCountLabel(context, overview.totalArtists)} ・ '
          '${_albumCountLabel(context, overview.totalAlbums)}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (topTrack != null) ...[
          const SizedBox(height: 18),
          _TopTrackLine(
            track: topTrack,
            isSupplemental: _isOutsideLibrary(nativeOverview, topTrack),
          ),
        ],
      ],
    );
  }
}

class _TopTrackLine extends StatelessWidget {
  const _TopTrackLine({required this.track, required this.isSupplemental});

  final LibraryTrack track;
  final bool isSupplemental;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showTrackDetailSheet(
          context,
          track,
          isSupplemental: isSupplemental,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.equalizer, color: theme.colorScheme.primary, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t(context, 'Top song', 'トップ曲'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    _EllipsisTextWithTooltip(
                      track.title,
                      style: theme.textTheme.titleMedium,
                      triggerMode: TooltipTriggerMode.longPress,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewSignals extends StatelessWidget {
  const _OverviewSignals({
    required this.hours,
    required this.skips,
    required this.skipRate,
  });

  final String hours;
  final String skips;
  final String skipRate;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _SignalTile(
        icon: Icons.schedule,
        label: _t(context, 'Hours', '時間'),
        value: hours,
      ),
      _SignalTile(
        icon: Icons.fast_forward,
        label: _t(context, 'Skips', 'スキップ'),
        value: skips,
      ),
      _SignalTile(
        icon: Icons.speed,
        label: _t(context, 'Skip rate', 'スキップ率'),
        value: skipRate,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _overviewMetricColumns(
          context,
          constraints.maxWidth,
          tiles.map((tile) => tile.label),
          horizontalPadding: 24,
          gap: 10,
        );
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ],
        );
      },
    );
  }
}

/// Equal metrics should share the same baseline. Avoid tiny labels or split
/// words in long translations by choosing columns from measured label widths.
int _overviewMetricColumns(
  BuildContext context,
  double width,
  Iterable<String> labels, {
  required double horizontalPadding,
  required double gap,
}) {
  final style = Theme.of(context).textTheme.labelMedium
      ?.copyWith(fontWeight: FontWeight.w700);
  final scaler = MediaQuery.textScalerOf(context);
  var minimum = 88.0;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    minimum = math.max(minimum, painter.width + horizontalPadding + 2);
    painter.dispose();
  }
  for (final columns in [3, 2]) {
    if ((width - (columns - 1) * gap) / columns >= minimum) return columns;
  }
  return 1;
}

class _SignalTile extends StatelessWidget {
  const _SignalTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      key: ValueKey('overview-signal-$label'),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            const SizedBox(height: 10),
            _AdaptiveValueText(
              value: value,
              tooltipMessage: '$label: $value',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _showOverviewListeningCalendar(
  BuildContext context, {
  required LibraryOverview overview,
  required SnapshotHistory history,
}) {
  showModalBottomSheet<void>(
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
                  tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              _ActivityHeatmapCard(
                overview: overview,
                history: history,
                expanded: true,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SnapshotStatusPanel extends ConsumerWidget {
  const _SnapshotStatusPanel({
    required this.history,
    required this.overview,
    required this.isDemo,
    this.historyPending = false,
  });

  final SnapshotHistory history;
  final LibraryOverview overview;
  final bool isDemo;
  final bool historyPending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(listeningHistorySyncStateProvider);
    final cloudSyncEnabled = ref.watch(snapshotCloudSyncProvider);
    final onSync = isDemo || syncState.isSyncing
        ? null
        : () => ref
              .read(musicStatsControllerProvider.notifier)
              .syncCloudSnapshots();
    final theme = Theme.of(context);
    final number = _numberFormat(context);
    final latest = history.latest;
    final previous = history.previous;
    final delta = previous == null || latest == null
        ? null
        : listeningActivityDelta(previous: previous, current: latest);

    if (historyPending || latest == null) {
      final hasDatedHistory =
          !historyPending &&
          !isDemo &&
          ref.watch(countedSupplementalEventsProvider).isNotEmpty;
      return GlassSurface.section(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.calendar_month_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _t(context, 'Daily listening records', '日々の聴取記録'),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (!historyPending) ...[
                        const SizedBox(height: 3),
                        Text(
                          isDemo
                              ? _t(
                                  context,
                                  'Available after iOS Music access is granted.',
                                  'iOSミュージックへのアクセス許可後に利用できます。',
                                )
                              : _t(
                                  context,
                                  'The first listening record will be saved after the next library update.',
                                  '次回のライブラリ更新後に最初の聴取記録を保存します。',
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
              ],
            ),
            if (historyPending) ...[
              const SizedBox(height: 12),
              Text(
                _t(context, 'Listening record trend', '再生回数の推移'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 10),
              _LoadingSkeleton(
                label: _listeningHistoryLoadingLabel(context),
                showStatus: true,
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SkeletonBlock(height: 1),
                    SizedBox(height: 25),
                    _SkeletonBlock(height: 1),
                    SizedBox(height: 25),
                    _SkeletonBlock(height: 1),
                  ],
                ),
              ),
            ] else if (hasDatedHistory) ...[
              const SizedBox(height: 12),
              _SnapshotTrendChart(history: history),
            ],
          ],
        ),
      );
    }

    final latestDate = _dateTimeFormat(context).format(latest.capturedAt);
    final daysSinceLatest = history.daysSinceLatest(DateTime.now());
    final observedDays = delta?.observedDays ?? 0;
    const previewCount = 3;
    final deltas =
        delta?.trackDeltas
            .where((track) => track.playDelta > 0)
            .toList(growable: false) ??
        const <TrackCounterDelta>[];
    final gainsTitle = _t(
      context,
      'Top gains since previous record',
      '再生回数が増えた曲',
    );

    Widget deltaRow(TrackCounterDelta delta) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _SnapshotDeltaRow(delta: delta, overview: overview),
    );

    return GlassSurface.section(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.stacked_bar_chart_rounded,
                color: theme.colorScheme.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _t(context, 'Daily listening records', '日々の聴取記録'),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const ValueKey('overview-calendar-link'),
                tooltip: _t(
                  context,
                  'Open listening calendar',
                  '聴取カレンダーを開く',
                  zh: '打开听歌日历',
                  ko: '청취 캘린더 열기',
                ),
                onPressed: () => _showOverviewListeningCalendar(
                  context,
                  overview: overview,
                  history: history,
                ),
                icon: const Icon(Icons.calendar_month_outlined),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final metrics = [
                _SnapshotMetric(
                  label: _t(context, 'Window', '期間'),
                  value: delta == null && history.previous != null
                      ? _t(context, 'Unavailable', '利用不可')
                      : observedDays <= 0
                      ? _t(context, 'Baseline', '基準値')
                      : _dayCountLabel(context, observedDays),
                ),
                _SnapshotMetric(
                  label: _t(context, 'New plays', '再生回数'),
                  value: delta == null
                      ? '—'
                      : '+${number.format(delta.totalPlayDelta)}',
                ),
                _SnapshotMetric(
                  label: _t(context, 'New skips', 'スキップ回数'),
                  value: delta == null
                      ? '—'
                      : '+${number.format(delta.totalSkipDelta)}',
                ),
              ];

              final columns = _overviewMetricColumns(
                context,
                constraints.maxWidth,
                metrics.map((metric) => metric.label),
                horizontalPadding: 0,
                gap: 12,
              );
              final itemWidth =
                  (constraints.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final metric in metrics)
                    SizedBox(width: itemWidth, child: metric),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          _SnapshotTrendChart(history: history),
          if (deltas.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              gainsTitle,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            for (final delta in deltas.take(previewCount)) deltaRow(delta),
            if (deltas.length > previewCount)
              TextButton.icon(
                onPressed: () => _showSongListSheet(
                  context,
                  title: gainsTitle,
                  itemCount: deltas.length,
                  itemBuilder: (context, index) => deltaRow(deltas[index]),
                ),
                icon: const Icon(Icons.list_rounded),
                label: Text(_seeAllSongsLabel(context, deltas.length)),
              ),
          ] else if (delta != null) ...[
            const SizedBox(height: 12),
            Text(
              _t(
                context,
                'No play-count changes were found between the last two records.',
                '直近2回の記録では再生回数の変化はありませんでした。',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 10),
          _RecordingSyncDisclosure(
            latestDate: latestDate,
            recordCount: history.snapshotCount,
            daysSinceLatest: daysSinceLatest,
            syncState: syncState,
            cloudSyncEnabled: cloudSyncEnabled,
            onSync: onSync,
          ),
        ],
      ),
    );
  }
}

class _RecordingSyncDisclosure extends StatelessWidget {
  const _RecordingSyncDisclosure({
    required this.latestDate,
    required this.recordCount,
    required this.daysSinceLatest,
    required this.syncState,
    required this.cloudSyncEnabled,
    required this.onSync,
  });

  final String latestDate;
  final int recordCount;
  final int daysSinceLatest;
  final SnapshotSyncState syncState;
  final bool cloudSyncEnabled;
  final VoidCallback? onSync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = syncState.result?.status;
    final needsAttention =
        daysSinceLatest >= 3 ||
        cloudSyncEnabled ||
        syncState.isSyncing ||
        status == SnapshotSyncStatus.partial ||
        status == SnapshotSyncStatus.noAccount ||
        status == SnapshotSyncStatus.unavailable ||
        status == SnapshotSyncStatus.error;
    final statusLine = _SnapshotSyncStatusLine(
      state: syncState,
      cloudSyncEnabled: cloudSyncEnabled,
      daysSinceLatest: daysSinceLatest,
      onSync: onSync,
    );
    final border = Border(
      top: BorderSide(color: theme.colorScheme.outlineVariant),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Active sync, sync actions and failures must not be hidden.
        if (needsAttention)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: statusLine,
          ),
        ExpansionTile(
          key: const PageStorageKey('overview-recording-sync-disclosure'),
          shape: border,
          collapsedShape: border,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          leading: Icon(
            Icons.cloud_outlined,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          title: Text(
            _t(
              context,
              'Recording and sync',
              '記録・同期',
              zh: '记录与同步',
              ko: '기록 및 동기화',
            ),
            style: theme.textTheme.labelLarge,
          ),
          subtitle: Align(
            alignment: Alignment.centerLeft,
            child: _StatusPill(label: _dayCountLabel(context, recordCount)),
          ),
          children: [
            Text(
              _t(
                context,
                'Last recorded $latestDate',
                '最終記録 $latestDate',
                zh: '最后记录 $latestDate',
                ko: '마지막 기록 $latestDate',
                template: 'Last recorded {0}',
                values: () => [latestDate],
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!needsAttention) ...[const SizedBox(height: 10), statusLine],
          ],
        ),
      ],
    );
  }
}

class _SnapshotSyncStatusLine extends StatelessWidget {
  const _SnapshotSyncStatusLine({
    required this.state,
    required this.cloudSyncEnabled,
    required this.daysSinceLatest,
    required this.onSync,
  });

  final SnapshotSyncState state;
  final bool cloudSyncEnabled;
  final int daysSinceLatest;
  final VoidCallback? onSync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = state.result;
    final syncLabel = !cloudSyncEnabled
        ? _t(context, 'iCloud sync off', 'iCloud同期オフ')
        : state.isSyncing
        ? _t(context, 'Syncing with iCloud', 'iCloudと同期中')
        : _snapshotSyncResultLabel(context, result?.status);
    final recordLabel = daysSinceLatest <= 0
        ? _t(context, 'Recorded today', '本日記録済み')
        : _t(
            context,
            '$daysSinceLatest days since the last record',
            '最終記録から$daysSinceLatest日',
            zh: '距上次记录 $daysSinceLatest 天',
            ko: '$daysSinceLatest일 전 마지막 기록',
            template: "{0} days since the last record",
            values: () => [_numberFormat(context).format(daysSinceLatest)],
          );
    final warning = daysSinceLatest >= 3;

    return Row(
      children: [
        Icon(
          warning
              ? Icons.history_toggle_off_rounded
              : cloudSyncEnabled
              ? Icons.cloud_outlined
              : Icons.cloud_off_outlined,
          size: 20,
          color: warning ? theme.colorScheme.error : theme.colorScheme.primary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                recordLabel,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                syncLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (cloudSyncEnabled)
          IconButton(
            tooltip: _t(context, 'Sync now', '今すぐ同期'),
            onPressed: onSync,
            icon: state.isSyncing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
      ],
    );
  }
}

String _snapshotSyncResultLabel(
  BuildContext context,
  SnapshotSyncStatus? status,
) {
  return switch (status) {
    SnapshotSyncStatus.synced => _t(
      context,
      'iCloud sync complete',
      'iCloud同期完了',
    ),
    SnapshotSyncStatus.unchanged => _t(
      context,
      'iCloud is up to date',
      'iCloudは最新です',
    ),
    SnapshotSyncStatus.partial => _t(
      context,
      'iCloud sync partially complete',
      'iCloud同期が一部未完了です',
    ),
    SnapshotSyncStatus.noAccount => _t(
      context,
      'Sign in to iCloud to sync',
      '同期するにはiCloudへサインインしてください',
    ),
    SnapshotSyncStatus.unavailable => _t(
      context,
      'iCloud is unavailable',
      'iCloudを利用できません',
    ),
    SnapshotSyncStatus.error => _t(
      context,
      'iCloud sync failed',
      'iCloud同期に失敗しました',
    ),
    SnapshotSyncStatus.disabled => _t(context, 'iCloud sync off', 'iCloud同期オフ'),
    null => _t(context, 'iCloud sync pending', 'iCloud同期を確認中'),
  };
}

class _SnapshotMetric extends StatelessWidget {
  const _SnapshotMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
            _AdaptiveValueText(
              value: value,
              tooltipMessage: '$label: $value',
              style: theme.textTheme.titleLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _SnapshotTrendChart extends ConsumerWidget {
  const _SnapshotTrendChart({required this.history});

  final SnapshotHistory history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isUpdating =
        ref.watch(statsRefreshInFlightProvider) ||
        ref.watch(snapshotSyncStateProvider.select((s) => s.isSyncing));
    final number = _numberFormat(context);
    final projection = projectListeningEvents(
      history: history,
      events: ref.watch(countedSupplementalEventsProvider),
      dailyOnly: false,
    );
    final supplementalEvents = projection.uncoveredEvents;
    final values = _snapshotTrendValues(
      context,
      history,
      supplementalEvents: supplementalEvents,
      relocations: projection.relocations,
    );
    final maxPlayDelta = values.fold<int>(
      0,
      (current, value) => value.playDelta > current ? value.playDelta : current,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.stacked_bar_chart_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _t(context, 'Listening record trend', '再生回数の推移'),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            if (isUpdating)
              SizedBox.square(
                key: const ValueKey('snapshot-trend-updating'),
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.primary,
                  semanticsLabel: _t(
                    context,
                    'Updating',
                    '更新中',
                    zh: '正在更新',
                    ko: '업데이트 중',
                  ),
                ),
              ),
          ],
        ),
        if (values.any((value) => value.possibleDelayedDuplicates > 0))
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 2),
            child: Text(
              _t(
                context,
                'Some plays may be counted twice.',
                '再生数に重複の可能性があります。',
                zh: '播放次数可能存在重复计数。',
                ko: '재생 횟수가 중복 집계되었을 수 있습니다.',
              ),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const SizedBox(height: 12),
        if (values.isEmpty)
          Text(
            _t(
              context,
              'Two days of records are needed.',
              '表示には2日分の記録が必要です。',
              zh: '需要两天的收听记录。',
              ko: '이틀간의 청취 기록이 필요합니다.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          )
        else
          ...values.map(
            (value) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _SnapshotTrendBar(
                key: ValueKey('snapshot-trend-${value.label}'),
                value: value,
                maxPlayDelta: maxPlayDelta,
                trailing:
                    '+${number.format(value.playDelta)}${value.possibleDelayedDuplicates > 0 && !value.uncertaintyAttributionChanged ? '*' : ''}',
              ),
            ),
          ),
      ],
    );
  }
}

class _SnapshotTrendBar extends StatelessWidget {
  const _SnapshotTrendBar({
    super.key,
    required this.value,
    required this.maxPlayDelta,
    required this.trailing,
  });

  final _SnapshotTrendValue value;
  final int maxPlayDelta;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = maxPlayDelta <= 0 ? 0.0 : value.playDelta / maxPlayDelta;

    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            value.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: ColoredBox(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.32),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: ratio.clamp(0.0, 1.0),
                  child: SizedBox(
                    height: 9,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 54,
          child: Text(
            trailing,
            textAlign: TextAlign.end,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _SnapshotDeltaRow extends ConsumerWidget {
  const _SnapshotDeltaRow({required this.delta, required this.overview});

  final TrackCounterDelta delta;
  final LibraryOverview overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final number = _numberFormat(context);
    final content = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                delta.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                delta.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '+${number.format(delta.playDelta)}',
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w900,
          ),
        ),
        Icon(
          Icons.chevron_right_rounded,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ],
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showRecordedTrackDetails(context, ref, overview, delta),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: content,
        ),
      ),
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({
    required this.overview,
    this.includesSupplemental = false,
  });

  final LibraryOverview overview;
  final bool includesSupplemental;

  @override
  Widget build(BuildContext context) {
    final number = _numberFormat(context);
    final values = [
      _SummaryValue(
        icon: Icons.person,
        label: _t(context, 'Artists', 'アーティスト'),
        value: number.format(overview.totalArtists),
        onTap: overview.tracks.isEmpty
            ? null
            : () => _showLibraryGroupListSheet(
                context,
                title: _t(context, 'Artists', 'アーティスト'),
                subtitle: includesSupplemental
                    ? _t(
                        context,
                        'Included artists',
                        '含まれるアーティスト',
                        zh: '包含的艺人',
                        ko: '포함된 아티스트',
                      )
                    : _t(
                        context,
                        'All artist groups in the current library',
                        '現在のライブラリ内のアーティスト一覧',
                      ),
                icon: Icons.person_rounded,
                groups: _libraryGroupsForMode(
                  context,
                  _LibraryBrowseMode.artists,
                  overview.tracks,
                  _LibrarySortMode.plays,
                ),
              ),
      ),
      _SummaryValue(
        icon: Icons.album,
        label: _t(context, 'Albums', 'アルバム'),
        value: number.format(overview.totalAlbums),
        onTap: overview.tracks.isEmpty
            ? null
            : () => _showLibraryGroupListSheet(
                context,
                title: _t(context, 'Albums', 'アルバム'),
                subtitle: includesSupplemental
                    ? _t(
                        context,
                        'Included albums',
                        '含まれるアルバム',
                        zh: '包含的专辑',
                        ko: '포함된 앨범',
                      )
                    : _t(
                        context,
                        'All album groups in the current library',
                        '現在のライブラリ内のアルバム一覧',
                      ),
                icon: Icons.album_rounded,
                groups: _libraryGroupsForMode(
                  context,
                  _LibraryBrowseMode.albums,
                  overview.tracks,
                  _LibrarySortMode.plays,
                ),
              ),
      ),
      _SummaryValue(
        icon: Icons.music_note,
        label: _t(context, 'Tracks', '曲'),
        value: number.format(overview.totalTracks),
        onTap: overview.tracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: _t(context, 'All songs', 'すべての曲'),
                subtitle: includesSupplemental
                    ? _t(
                        context,
                        'Included songs',
                        '含まれる曲',
                        zh: '包含的歌曲',
                        ko: '포함된 곡',
                      )
                    : _t(context, 'Library tracks', 'ライブラリ内の曲'),
                icon: Icons.music_note_rounded,
                tracks: _sortLibraryTracks(
                  overview.tracks,
                  _LibrarySortMode.plays,
                ),
              ),
      ),
      _SummaryValue(
        icon: Icons.schedule,
        label: _t(context, 'Hours', '時間'),
        value: _hoursLabel(context, overview.totalListeningSeconds),
        onTap: overview.tracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: _t(context, 'Listening time', '再生時間'),
                subtitle: _t(
                  context,
                  'Songs sorted by total listening time',
                  '総再生時間が長い曲',
                ),
                icon: Icons.schedule_rounded,
                tracks: _tracksByListeningTime(overview.tracks),
              ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
        final columns = largeText || constraints.maxWidth < 280
            ? 1
            : constraints.maxWidth >= 620
            ? 4
            : 2;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var index = 0; index < values.length; index++)
              SizedBox(
                width: width,
                child: _SummaryCard(
                  key: ValueKey('overview-summary-card-$index'),
                  value: values[index],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.value, super.key});

  final _SummaryValue value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(18);
    final content = GlassSurface.section(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Two-column phone cards are too narrow for labels such as
          // "アーティスト" next to a full-size icon, so tighten the icon slot.
          final compact = constraints.maxWidth < 160;
          final iconBox = compact ? 22.0 : 28.0;
          return Row(
            children: [
              Container(
                width: iconBox,
                height: iconBox,
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  value.icon,
                  color: theme.colorScheme.primary,
                  size: compact ? 18 : 20,
                ),
              ),
              SizedBox(width: compact ? 8 : 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _AdaptiveValueText(
                      value: value.value,
                      tooltipMessage: '${value.label}: ${value.value}',
                      triggerMode: TooltipTriggerMode.longPress,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      value.label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (value.onTap != null) ...[
                SizedBox(width: compact ? 2 : 6),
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

    if (value.onTap == null) {
      return content;
    }

    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(borderRadius: radius, onTap: value.onTap, child: content),
    );
  }
}
