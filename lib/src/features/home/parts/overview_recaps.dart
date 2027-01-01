part of '../home_screen.dart';

class _RecapHighlightsPanel extends StatelessWidget {
  const _RecapHighlightsPanel({
    required this.overview,
    required this.history,
    required this.historyPending,
  });

  final LibraryOverview overview;
  final SnapshotHistory history;
  final bool historyPending;

  Widget _buildSummary(BuildContext context) {
    final firstArtistListeningDates = _firstArtistListeningDates(history);
    final week = _periodRecap(
      history: history,
      period: _RecapPeriod.week,
      now: overview.generatedAt,
      firstArtistListeningDates: firstArtistListeningDates,
    );
    final month = _periodRecap(
      history: history,
      period: _RecapPeriod.month,
      now: overview.generatedAt,
      firstArtistListeningDates: firstArtistListeningDates,
    );
    final year = _periodRecap(
      history: history,
      period: _RecapPeriod.year,
      now: overview.generatedAt,
      firstArtistListeningDates: firstArtistListeningDates,
    );
    return _RecapSummaryCard(
      overview: overview,
      week: week,
      month: month,
      year: year,
      milestones: _milestoneForecasts(context, overview, history),
      burnout: _burnoutSummary(context, overview, history),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (historyPending) {
      return _LoadingSkeleton(
        label: _listeningHistoryLoadingLabel(context),
        child: const _SkeletonRows(count: 3),
      );
    }
    return _buildSummary(context);
  }
}

class _TasteAndCollectionPanel extends StatelessWidget {
  const _TasteAndCollectionPanel({required this.overview});

  final LibraryOverview overview;

  @override
  Widget build(BuildContext context) {
    final rediscoveryTracks = _rediscoveryTracks(overview);
    final diversity = _diversityScore(overview);
    final albums = _albumCompletionValues(context, overview);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        final cards = [
          _RediscoveryCard(tracks: rediscoveryTracks),
          _DiversityScoreCard(score: diversity),
          _AlbumCompletionCard(albums: albums),
        ];

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 12),
              Expanded(child: cards[1]),
              const SizedBox(width: 12),
              Expanded(child: cards[2]),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cards[0],
            const SizedBox(height: 12),
            cards[1],
            const SizedBox(height: 12),
            cards[2],
          ],
        );
      },
    );
  }
}

class _RecapSummaryCard extends StatefulWidget {
  const _RecapSummaryCard({
    required this.overview,
    required this.week,
    required this.month,
    required this.year,
    required this.milestones,
    required this.burnout,
  });

  final LibraryOverview overview;
  final _PeriodRecap week;
  final _PeriodRecap month;
  final _PeriodRecap year;
  final List<_MilestoneForecast> milestones;
  final _BurnoutSummary burnout;

  bool get hasExportData =>
      week.hasData ||
      month.hasData ||
      year.hasData ||
      milestones.isNotEmpty ||
      burnout.burnoutTrack != null ||
      burnout.evergreenTrack != null;

  @override
  State<_RecapSummaryCard> createState() => _RecapSummaryCardState();
}

class _RecapSummaryCardState extends State<_RecapSummaryCard> {
  final _captureKey = GlobalKey();
  bool _isExporting = false;
  bool _hideListeningDetails = false;
  _RecapShareScope _shareScope = _RecapShareScope.week;

  String get _fileStem => widget.overview.isDemo
      ? 'songbrief-sample-recap-${_shareScope.name}'
      : 'songbrief-recap-${_shareScope.name}';

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SegmentedButton<_RecapShareScope>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  padding: WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 6),
                  ),
                ),
                segments: [
                  ButtonSegment(
                    value: _RecapShareScope.week,
                    label: Text(
                      _t(context, 'Week', '週間'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment(
                    value: _RecapShareScope.month,
                    label: Text(
                      _t(context, 'Month', '月間'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment(
                    value: _RecapShareScope.summary,
                    label: Text(
                      _t(context, 'Summary', '総合'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                selected: {_shareScope},
                onSelectionChanged: _isExporting
                    ? null
                    : (selection) {
                        setState(() => _shareScope = selection.first);
                      },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: _hideListeningDetails
                  ? _t(context, 'Show song details', '曲の情報を表示')
                  : _t(context, 'Hide song details', '曲の情報を隠す'),
              onPressed: _isExporting
                  ? null
                  : () {
                      setState(
                        () => _hideListeningDetails = !_hideListeningDetails,
                      );
                    },
              icon: Icon(
                _hideListeningDetails
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        RepaintBoundary(
          key: _captureKey,
          child: _RecapSummaryCardContent(
            overview: widget.overview,
            week: widget.week,
            month: widget.month,
            year: widget.year,
            milestones: widget.milestones,
            burnout: widget.burnout,
            shareScope: _shareScope,
            hideListeningDetails: _hideListeningDetails,
          ),
        ),
        if (widget.hasExportData) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _isExporting ? null : _saveImage,
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(_t(context, 'Save PNG', 'PNG保存')),
                ),
                FilledButton.tonalIcon(
                  onPressed: _isExporting ? null : _shareImage,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: Text(_t(context, 'Share', '共有')),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<Uint8List> _captureImageBytes() async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary =
        _captureKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError('Recap card is not ready.');
    }
    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final byteData = await image.toByteData(format: ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Could not encode recap image.');
      }
      return byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
    } finally {
      image.dispose();
    }
  }

  Rect? _shareOrigin() {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return null;
    }
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  Future<void> _withExportFeedback({
    required Future<void> Function() action,
    required String failureEn,
    required String failureJa,
  }) async {
    if (_isExporting) {
      return;
    }
    setState(() {
      _isExporting = true;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failureMessage = _t(context, failureEn, failureJa);
    try {
      await action();
    } on Object {
      if (mounted) {
        messenger?.showSnackBar(SnackBar(content: Text(failureMessage)));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }
    }
  }

  Future<void> _saveImage() {
    return _withExportFeedback(
      failureEn: 'Could not save the recap image.',
      failureJa: 'リキャップ画像を保存できませんでした。',
      action: () async {
        final cancelledMessage = _t(
          context,
          'Image save was cancelled.',
          '画像保存をキャンセルしました。',
        );
        final savedMessage = _t(
          context,
          'Recap image saved.',
          'リキャップ画像を保存しました。',
        );
        final bytes = await _captureImageBytes();
        if (!mounted) {
          return;
        }
        final saved = await _shareFileForSaving(
          context,
          bytes: bytes,
          fileName: '$_fileStem.png',
          mimeType: 'image/png',
        );

        if (!mounted) {
          return;
        }
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(saved ? savedMessage : cancelledMessage)),
        );
      },
    );
  }

  Future<void> _shareImage() {
    return _withExportFeedback(
      failureEn: 'Could not share the recap image.',
      failureJa: 'リキャップ画像を共有できませんでした。',
      action: () async {
        final title = widget.overview.isDemo
            ? _t(
                context,
                'SongBrief Sample Recap',
                'SongBrief リキャップ（サンプル）',
                zh: 'SongBrief 回顾示例',
                ko: 'SongBrief 리캡 예시',
              )
            : _t(context, 'SongBrief Recap', 'SongBriefリキャップ');
        final shareText = widget.overview.isDemo
            ? _t(
                context,
                'A sample SongBrief listening recap',
                'SongBriefのリキャップ見本',
                zh: 'SongBrief 收听回顾示例',
                ko: 'SongBrief 청취 리캡 예시',
              )
            : _t(
                context,
                'My SongBrief ${_shareScope.name} listening recap',
                'SongBriefの${_recapShareScopeLabel(context, _shareScope)}リキャップ',
                zh: '我的 SongBrief ${_recapShareScopeLabel(context, _shareScope)}收听回顾',
                ko: '나의 SongBrief ${_recapShareScopeLabel(context, _shareScope)} 청취 리캡',
                template: "My SongBrief {0} listening recap",
                values: () => [_recapShareScopeLabel(context, _shareScope)],
              );
        final unavailableMessage = _t(
          context,
          'Sharing is not available on this device.',
          'この端末では共有を利用できません。',
        );
        final shareOrigin = _shareOrigin();
        final bytes = await _captureImageBytes();
        final result = await SharePlus.instance.share(
          ShareParams(
            title: title,
            text: shareText,
            files: [
              XFile.fromData(
                bytes,
                mimeType: 'image/png',
                name: '$_fileStem.png',
              ),
            ],
            fileNameOverrides: ['$_fileStem.png'],
            sharePositionOrigin: shareOrigin,
          ),
        );

        if (!mounted || result.status != ShareResultStatus.unavailable) {
          return;
        }
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(unavailableMessage)));
      },
    );
  }
}

class _RecapSummaryCardContent extends StatelessWidget {
  const _RecapSummaryCardContent({
    required this.overview,
    required this.week,
    required this.month,
    required this.year,
    required this.milestones,
    required this.burnout,
    required this.shareScope,
    required this.hideListeningDetails,
  });

  final LibraryOverview overview;
  final _PeriodRecap week;
  final _PeriodRecap month;
  final _PeriodRecap year;
  final List<_MilestoneForecast> milestones;
  final _BurnoutSummary burnout;
  final _RecapShareScope shareScope;
  final bool hideListeningDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = _numberFormat(context);
    final topRecapTrack = switch (shareScope) {
      _RecapShareScope.week => week.topTrack,
      _RecapShareScope.month => month.topTrack,
      _RecapShareScope.summary => _strongestRecapTrack(week, month, year),
    };
    final artistRecap = switch (shareScope) {
      _RecapShareScope.week => week,
      _RecapShareScope.month => month,
      _RecapShareScope.summary => year,
    };
    final periods = switch (shareScope) {
      _RecapShareScope.week => [(_t(context, 'This week', '今週'), week)],
      _RecapShareScope.month => [(_t(context, 'This month', '今月'), month)],
      _RecapShareScope.summary => [
        (_t(context, 'This week', '今週'), week),
        (_t(context, 'This month', '今月'), month),
        (_t(context, 'This year', '今年'), year),
      ],
    };
    final hidden = _t(context, 'Hidden for sharing', '共有用に非表示');
    final none = _t(context, 'None yet', 'まだありません');
    final noData = _t(
      context,
      'Not enough records',
      '記録がまだ不足',
      zh: '记录不足',
      ko: '기록 부족',
    );
    final hasPeriodRecords = periods.any((item) => item.$2.hasData);
    final highlights = [
      (
        _t(context, 'Top song', 'トップ曲'),
        !hasPeriodRecords
            ? noData
            : topRecapTrack == null
            ? none
            : hideListeningDetails
            ? hidden
            : '${topRecapTrack.title} ${_recapSignedPlays(context, topRecapTrack.playDelta)}',
      ),
      (
        _t(context, 'New artists', '新しいアーティスト', zh: '新艺人', ko: '새 아티스트'),
        artistRecap.hasData
            ? number.format(artistRecap.newArtistCount)
            : noData,
      ),
      if (milestones.isNotEmpty)
        (
          _t(context, 'Next milestone', '次の節目'),
          hideListeningDetails
              ? hidden
              : '${milestones.first.label} / ${milestones.first.daysLabel}',
        ),
      (
        _t(context, 'Listening curve', '聴き方の変化'),
        !burnout.hasEvidence || !hasPeriodRecords
            ? noData
            : hideListeningDetails &&
                  (burnout.burnoutTrack != null ||
                      burnout.evergreenTrack != null)
            ? hidden
            : burnout.burnoutTrack?.title ??
                  burnout.evergreenTrack?.title ??
                  _t(context, 'No sharp change', '大きな変化なし'),
      ),
    ];
    final colors = theme.colorScheme;
    final label = theme.textTheme.labelMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final date = DateFormat.yMMMd(_localeName(context))
        .format(overview.generatedAt);

    // The canvas behind the rounded corners is opaque in the shared PNG.
    return ColoredBox(
      key: const ValueKey('recap-poster'),
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.lerp(colors.surface, colors.primary, .022),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  _t(context, 'Recap', 'リキャップ', zh: '回顾', ko: '리캡'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 3,
                children: [
                  Text(
                    'SONGBRIEF',
                    style: label?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                  ),
                  Text(
                    _t(
                      context,
                      'As of $date',
                      '$date 時点',
                      zh: '截至 $date',
                      ko: '$date 기준',
                      template: "As of {0}",
                      values: () => [date],
                    ),
                    style: label,
                  ),
                  if (overview.isDemo)
                    Text(
                      _t(
                        context,
                        'Sample data',
                        'サンプルデータ',
                        zh: '示例数据',
                        ko: '예시 데이터',
                      ),
                      key: const ValueKey('recap-sample-label'),
                      style: label?.copyWith(fontWeight: FontWeight.w800),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, bounds) {
                  final tiles = [
                    for (final (name, recap) in periods)
                      _RecapPeriodLedger(title: name, recap: recap),
                  ];
                  if (bounds.maxWidth >= 670 &&
                      MediaQuery.textScalerOf(context).scale(16) <= 21 &&
                      tiles.length > 1) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, tile) in tiles.indexed) ...[
                          if (i > 0) const SizedBox(width: 18),
                          Expanded(child: tile),
                        ],
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, tile) in tiles.indexed) ...[
                        if (i > 0) const Divider(height: 24),
                        tile,
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(
                  periods.any((period) => period.$2.crossesPeriodBoundary)
                      ? _t(
                          context,
                          'Observed interval highlights',
                          '観測期間のハイライト',
                          zh: '观测区间亮点',
                          ko: '관측 구간의 주요 내용',
                        )
                      : _t(context, 'Highlights', 'ハイライト'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              for (final (i, (name, value)) in highlights.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 13,
                    color: colors.outlineVariant.withValues(alpha: .54),
                  ),
                _RecapLine(label: name, value: value),
              ],
              if (!week.hasData && !month.hasData && !year.hasData) ...[
                const SizedBox(height: 14),
                _AnalyticsEmptyState(
                  label: _t(
                    context,
                    'Recaps appear after daily listening records accumulate.',
                    '日々の聴取記録がたまるとリキャップが表示されます。',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RecapPeriodLedger extends StatelessWidget {
  const _RecapPeriodLedger({required this.title, required this.recap});

  final String title;
  final _PeriodRecap recap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = _numberFormat(context);
    final known = recap.hasData;
    final hours = _hoursLabel(context, recap.listeningSecondsDelta);
    final periodLabel = recap.measurementLabel(_localeName(context));
    final playCount = number.format(recap.playDelta);
    final label = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (recap.crossesPeriodBoundary) ...[
          Text(title, key: const ValueKey('recap-period-target'), style: label),
          const SizedBox(height: 5),
        ],
        Text(
          recap.crossesPeriodBoundary
              ? _t(
                  context,
                  'Cross-boundary observation',
                  '期間をまたぐ観測',
                  zh: '跨期观测',
                  ko: '기간 경계를 넘는 관측',
                )
              : title,
          key: const ValueKey('recap-period-heading'),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              known
                  ? _t(
                      context,
                      _playCountLabel(context, recap.playDelta),
                      '$playCount回再生',
                      zh: '播放 $playCount 次',
                      ko: '$playCount회 재생',
                    )
                  : '—',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (known)
              Text(
                _t(context, 'Recorded', '記録分', zh: '已记录', ko: '기록 기준'),
                style: label,
              ),
          ],
        ),
        if (periodLabel != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              _t(
                context,
                'Measured $periodLabel',
                '集計範囲 $periodLabel',
                zh: '统计范围 $periodLabel',
                ko: '집계 범위 $periodLabel',
                template: "Measured {0}",
                values: () => [periodLabel],
              ),
              key: const ValueKey('recap-measured-range'),
              style: label,
            ),
          ),
        const SizedBox(height: 8),
        if (recap.completedComparison case final comparison?)
          _CompletedRecapComparison(comparison: comparison)
        else
          Text(
            _t(
              context,
              'Matching completed-date records are not available.',
              '比較できる確定日の記録がありません。',
              zh: '缺少可比较的已结束日期记录。',
              ko: '비교할 수 있는 완료된 날짜의 기록이 없습니다.',
            ),
            key: const ValueKey('recap-comparison-unavailable'),
            style: label,
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            _RecapMetric(
              label: _t(context, 'Listening time', '聴取時間'),
              value: known
                  ? _t(
                      context,
                      '$hours h',
                      '$hours時間',
                      zh: '$hours 小时',
                      ko: '$hours시간',
                      template: "{0} h",
                      values: () => [hours],
                    )
                  : '—',
            ),
            _RecapMetric(
              label: _t(context, 'Skips', 'スキップ'),
              value: known ? number.format(recap.skipDelta) : '—',
            ),
            _RecapMetric(
              label: _t(
                context,
                'Elapsed days',
                '経過日数',
                zh: '跨度天数',
                ko: '경과 일수',
              ),
              value: known
                  ? _dayCountLabel(context, recap.observedDays)
                  : _t(context, 'Waiting', '待機中'),
            ),
          ],
        ),
      ],
    );
  }
}

class _RecapMetric extends StatelessWidget {
  const _RecapMetric({required this.label, required this.value});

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
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

_TrackDeltaSummary? _strongestRecapTrack(
  _PeriodRecap week,
  _PeriodRecap month,
  _PeriodRecap year,
) {
  final tracks = [
    week.topTrack,
    month.topTrack,
    year.topTrack,
  ].nonNulls.toList();
  if (tracks.isEmpty) {
    return null;
  }
  tracks.sort((a, b) => b.playDelta.compareTo(a.playDelta));
  return tracks.first;
}

class _RediscoveryCard extends StatelessWidget {
  const _RediscoveryCard({required this.tracks});

  final List<LibraryTrack> tracks;

  @override
  Widget build(BuildContext context) {
    const previewCount = 3;
    final title = _t(context, 'Rediscovery', '再発見');
    return _OverviewAnalysisCard(
      icon: Icons.history_toggle_off_rounded,
      title: title,
      subtitle: _t(
        context,
        'Favorites not played in 90+ days',
        '90日以上再生していないお気に入り',
      ),
      child: tracks.isEmpty
          ? _AnalyticsEmptyState(
              label: _t(
                context,
                'No old favorites need rediscovery.',
                '再発見候補はまだありません。',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final track in tracks.take(previewCount))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _RediscoveryTrackRow(track: track),
                  ),
                if (tracks.length > previewCount)
                  TextButton.icon(
                    onPressed: () => _showSongListSheet(
                      context,
                      title: title,
                      itemCount: tracks.length,
                      itemBuilder: (context, index) =>
                          _RediscoveryTrackRow(track: tracks[index]),
                    ),
                    icon: const Icon(Icons.list_rounded),
                    label: Text(_seeAllSongsLabel(context, tracks.length)),
                  ),
              ],
            ),
    );
  }
}

class _RediscoveryTrackRow extends StatelessWidget {
  const _RediscoveryTrackRow({required this.track});

  final LibraryTrack track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _showTrackDetailSheet(context, track),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.history_rounded,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      _t(
                        context,
                        '${track.artist} - ${_playCountLabel(context, track.playCount)}',
                        '${track.artist} ・ ${_playCountLabel(context, track.playCount)}',
                        zh: '${track.artist} · ${_playCountLabel(context, track.playCount)}',
                        ko: '${track.artist} · ${_playCountLabel(context, track.playCount)}',
                        template: "{0} - {1}",
                        values: () => [
                          track.artist,
                          _playCountLabel(context, track.playCount),
                        ],
                      ),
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

class _DiversityScoreCard extends StatelessWidget {
  const _DiversityScoreCard({required this.score});

  final _DiversityScore score;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _OverviewAnalysisCard(
      icon: Icons.travel_explore_rounded,
      title: _t(context, 'Diversity score', '聴取多様性スコア'),
      subtitle: _t(context, 'Focused listener to explorer', '一途リスナーから探検家まで'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                score.value.round().toString(),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text('/ 100', style: theme.textTheme.labelLarge),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: score.value / 100,
              minHeight: 10,
              backgroundColor: theme.colorScheme.outlineVariant.withValues(
                alpha: 0.35,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _t(context, 'Focused', '一途'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall,
                ),
              ),
              Expanded(
                child: Text(
                  _t(context, 'Explorer', '探検家'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _t(
              context,
              'Top 3 artists hold ${score.topThreeShare.toStringAsFixed(0)}% of plays.',
              '上位3アーティストが再生の${score.topThreeShare.toStringAsFixed(0)}%を占めています。',
              zh: '前 3 位艺人占播放次数的 ${score.topThreeShare.toStringAsFixed(0)}%。',
              ko: '상위 3명의 아티스트가 재생의 ${score.topThreeShare.toStringAsFixed(0)}%를 차지합니다.',
              template: "Top 3 artists hold {0}% of plays.",
              values: () => [score.topThreeShare.toStringAsFixed(0)],
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _AlbumCompletionCard extends StatefulWidget {
  const _AlbumCompletionCard({required this.albums});

  final List<_AlbumCompletionValue> albums;

  @override
  State<_AlbumCompletionCard> createState() => _AlbumCompletionCardState();
}

class _AlbumCompletionCardState extends State<_AlbumCompletionCard> {
  static const _initialVisibleCount = 4;
  static const _loadMoreCount = 4;

  int _visibleCount = _initialVisibleCount;

  @override
  void didUpdateWidget(covariant _AlbumCompletionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albums != widget.albums &&
        _visibleCount > widget.albums.length) {
      _visibleCount = _clampInt(
        _visibleCount,
        _initialVisibleCount,
        widget.albums.length,
      );
    }
  }

  void _loadMore() {
    setState(() {
      _visibleCount = _clampInt(
        _visibleCount + _loadMoreCount,
        _initialVisibleCount,
        widget.albums.length,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final visibleAlbums = widget.albums
        .take(_visibleCount)
        .toList(growable: false);
    return _OverviewAnalysisCard(
      icon: Icons.verified_rounded,
      title: _t(context, 'Album completion', 'アルバム制覇率'),
      subtitle: _t(context, 'Played-track coverage by album', 'アルバム内の再生済み曲の割合'),
      child: widget.albums.isEmpty
          ? _AnalyticsEmptyState(
              label: _t(
                context,
                'Album groups appear after the library is loaded.',
                'ライブラリの読み込み後に表示します。',
              ),
            )
          : Column(
              children: [
                for (final album in visibleAlbums)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _AlbumCompletionRow(album: album),
                  ),
                if (visibleAlbums.length < widget.albums.length)
                  _LoadMoreButton(
                    shownCount: visibleAlbums.length,
                    totalCount: widget.albums.length,
                    nextCount: _loadMoreCount,
                    onPressed: _loadMore,
                  ),
              ],
            ),
    );
  }
}

class _AlbumCompletionRow extends StatelessWidget {
  const _AlbumCompletionRow({required this.album});

  final _AlbumCompletionValue album;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = album.ratio * 100;
    final row = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${percent.round()}%',
              style: theme.textTheme.labelMedium?.copyWith(
                color: album.isComplete
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: album.ratio,
            minHeight: 8,
            backgroundColor: theme.colorScheme.outlineVariant.withValues(
              alpha: 0.34,
            ),
          ),
        ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showTrackGroupSheet(
          context,
          title: album.title,
          subtitle: _t(context, 'Album songs', 'アルバムの曲'),
          icon: Icons.album_rounded,
          tracks: album.tracks,
          rankingScope: RankingScope.albums,
          rankingTitle: _albumRankingTitle(album.tracks.first),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: row,
        ),
      ),
    );
  }
}

class _RecapLine extends StatelessWidget {
  const _RecapLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        if (bounds.maxWidth < 260 ||
            MediaQuery.textScalerOf(context).scale(16) >= 21) {
          return _RecapMetric(label: label, value: value);
        }
        final theme = Theme.of(context);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: bounds.maxWidth * .44,
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

enum _RecapShareScope { week, month, summary }

String _recapShareScopeLabel(BuildContext context, _RecapShareScope scope) {
  return switch (scope) {
    _RecapShareScope.week => _t(context, 'weekly', '週間'),
    _RecapShareScope.month => _t(context, 'monthly', '月間'),
    _RecapShareScope.summary => _t(context, 'summary', '総合'),
  };
}

enum _RecapPeriod { week, month, year }

class _PeriodRecap {
  const _PeriodRecap({
    required this.playDelta,
    required this.skipDelta,
    required this.listeningSecondsDelta,
    required this.observedDays,
    required this.newArtistCount,
    this.measuredFrom,
    this.measuredThrough,
    this.completedComparison,
    this.crossesPeriodBoundary = false,
    this.topTrack,
  });

  final int playDelta;
  final int skipDelta;
  final int listeningSecondsDelta;
  final int observedDays;
  final int newArtistCount;
  final RecapCompletedComparison? completedComparison;
  final bool crossesPeriodBoundary;
  final _TrackDeltaSummary? topTrack;

  final DateTime? measuredFrom;
  final DateTime? measuredThrough;

  bool get hasData => measuredFrom != null && measuredThrough != null;

  String? measurementLabel(String locale) {
    final from = measuredFrom?.toLocal();
    final until = measuredThrough?.toLocal();
    if (from == null || until == null) return null;
    final format = from.year == until.year
        ? DateFormat.MMMd(locale)
        : DateFormat.yMMMd(locale);
    if (DateUtils.isSameDay(from, until)) return format.format(from);
    return '${format.format(from)} – ${format.format(until)}';
  }
}

/// The main recap can include today's observation. Its comparison uses a
/// separate pair of matching completed-date prefixes, with both date ranges
/// and their recorded increases visible together.
class _CompletedRecapComparison extends StatelessWidget {
  const _CompletedRecapComparison({required this.comparison});

  final RecapCompletedComparison comparison;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final dateFormat = DateFormat.yMMMd(_localeName(context));
    String range(RecapCompletedWindow window) {
      final first = dateFormat.format(window.start);
      final last = dateFormat.format(window.lastDate);
      return first == last ? first : '$first – $last';
    }

    Widget row(RecapCompletedWindow window, int plays) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final dates = Text(range(window), style: label);
          final value = Text(
            _playCountLabel(context, plays),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          );
          if (constraints.maxWidth < 250 ||
              MediaQuery.textScalerOf(context).scale(1) >= 1.4) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [dates, value],
            );
          }
          return Row(
            children: [
              Expanded(flex: 3, child: dates),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Align(alignment: Alignment.centerRight, child: value),
              ),
            ],
          );
        },
      );
    }

    final difference = _recapSignedPlays(context, comparison.difference);
    return Column(
      key: const ValueKey('recap-completed-comparison'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _t(
            context,
            'Completed-date comparison (observed)',
            '確定日の比較（記録値）',
            zh: '已结束日期对比（观测值）',
            ko: '완료된 날짜 비교 (관측값)',
          ),
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        row(comparison.windows.current, comparison.currentPlays),
        const SizedBox(height: 3),
        row(comparison.windows.previous, comparison.previousPlays),
        const SizedBox(height: 4),
        Text(
          _t(
            context,
            'Observed change: $difference',
            '記録値の差: $difference',
            zh: '观测差值：$difference',
            ko: '관측값 차이: $difference',
            template: 'Observed change: {0}',
            values: () => [difference],
          ),
          style: label,
        ),
      ],
    );
  }
}

String _recapSignedPlays(BuildContext context, int value) {
  final sign = value > 0
      ? '+'
      : value < 0
      ? '−'
      : '';
  return '$sign${_playCountLabel(context, value.abs())}';
}

class _TrackDeltaSummary {
  const _TrackDeltaSummary({
    required this.id,
    required this.title,
    required this.artist,
    required this.playDelta,
  });

  final String id;
  final String title;
  final String artist;
  final int playDelta;
}

class _MilestoneForecast {
  const _MilestoneForecast({
    required this.icon,
    required this.label,
    required this.daysLabel,
  });

  final IconData icon;
  final String label;
  final String daysLabel;
}

class _BurnoutSummary {
  const _BurnoutSummary({
    required this.description,
    this.hasEvidence = false,
    this.burnoutTrack,
    this.evergreenTrack,
  });

  final String description;
  final bool hasEvidence;
  final _TrackDeltaSummary? burnoutTrack;
  final _TrackDeltaSummary? evergreenTrack;
}

class _DiversityScore {
  const _DiversityScore({required this.value, required this.topThreeShare});

  final double value;
  final double topThreeShare;
}

class _AlbumCompletionValue {
  const _AlbumCompletionValue({
    required this.title,
    required this.tracks,
    required this.playedTrackCount,
  });

  final String title;
  final List<LibraryTrack> tracks;
  final int playedTrackCount;

  int get totalTrackCount => tracks.length;
  double get ratio =>
      totalTrackCount == 0 ? 0 : playedTrackCount / totalTrackCount;
  bool get isComplete =>
      totalTrackCount > 0 && playedTrackCount == totalTrackCount;
}

class _TrackDeltaSeries {
  const _TrackDeltaSeries({
    required this.id,
    required this.title,
    required this.artist,
    required this.deltas,
  });

  final String id;
  final String title;
  final String artist;
  final List<int> deltas;

  int get total => deltas.fold<int>(0, (sum, value) => sum + value);
  int get activeIntervals => deltas.where((value) => value > 0).length;
  int get peak => deltas.fold<int>(0, math.max);
  int get recentTotal => deltas
      .skip(math.max(0, deltas.length - 2))
      .fold<int>(0, (sum, value) => sum + value);
  int get earlyTotal => deltas
      .take(math.max(1, deltas.length ~/ 2))
      .fold<int>(0, (sum, value) => sum + value);
}

final _recapComparisonCache =
    Expando<Map<RecapCalendarPeriod, (DateTime, RecapCompletedComparison?)>>();

RecapCompletedComparison? _cachedCompletedRecapComparison({
  required SnapshotHistory history,
  required RecapCalendarPeriod period,
  required DateTime now,
}) {
  final local = now.toLocal();
  final civilDate = DateTime.utc(local.year, local.month, local.day);
  final cache = _recapComparisonCache[history] ??= {};
  final cached = cache[period];
  if (cached != null && cached.$1 == civilDate) return cached.$2;
  final result = completedRecapComparison(
    history: history,
    period: period,
    now: now,
  );
  cache[period] = (civilDate, result);
  return result;
}

_PeriodRecap _periodRecap({
  required SnapshotHistory history,
  required _RecapPeriod period,
  required DateTime now,
  required List<DateTime> firstArtistListeningDates,
}) {
  final snapshots = history.snapshots;
  if (snapshots.length < 2) {
    return const _PeriodRecap(
      playDelta: 0,
      skipDelta: 0,
      listeningSecondsDelta: 0,
      observedDays: 0,
      newArtistCount: 0,
    );
  }

  final localNow = now.toLocal();
  final periodStart = switch (period) {
    _RecapPeriod.week => DateTime(
      localNow.year,
      localNow.month,
      localNow.day - localNow.weekday + DateTime.monday,
    ),
    _RecapPeriod.month => DateTime(localNow.year, localNow.month),
    _RecapPeriod.year => DateTime(localNow.year),
  };
  final completedComparison = _cachedCompletedRecapComparison(
    history: history,
    period: switch (period) {
      _RecapPeriod.week => RecapCalendarPeriod.week,
      _RecapPeriod.month => RecapCalendarPeriod.month,
      _RecapPeriod.year => RecapCalendarPeriod.year,
    },
    now: now,
  );
  final delta = history.latestDeltaSince(periodStart);
  if (delta == null) {
    return _PeriodRecap(
      playDelta: 0,
      skipDelta: 0,
      listeningSecondsDelta: 0,
      observedDays: 0,
      newArtistCount: 0,
      completedComparison: completedComparison,
    );
  }
  final baseline = delta.previous;
  final firstPlayed = delta.trackDeltas
      .where((item) => item.playDelta > 0)
      .firstOrNull;
  final topTrack = firstPlayed == null
      ? null
      : _TrackDeltaSummary(
          id: firstPlayed.id,
          title: firstPlayed.title,
          artist: firstPlayed.artist,
          playDelta: firstPlayed.playDelta,
        );
  return _PeriodRecap(
    playDelta: delta.totalPlayDelta,
    skipDelta: delta.totalSkipDelta,
    listeningSecondsDelta: delta.totalListeningSecondsDelta,
    observedDays: delta.observedDays,
    measuredFrom: baseline.capturedAt,
    measuredThrough: delta.current.capturedAt,
    crossesPeriodBoundary: baseline.capturedAt.isBefore(periodStart),
    newArtistCount: firstArtistListeningDates
        .where((date) => !date.isBefore(periodStart))
        .length,
    completedComparison: completedComparison,
    topTrack: topTrack,
  );
}

/// Finds the earliest date each artist could have been heard, from all
/// available track history. An undated imported count makes that date unknown.
List<DateTime> _firstArtistListeningDates(SnapshotHistory history) {
  final firstDates = <String, DateTime?>{};
  final normalizedNames = <String, String>{};
  final heardTracksByArtist = <String, Set<String>>{};
  final whitespace = RegExp(r'\s+');
  DailyLibrarySnapshot? previous;

  for (final snapshot in history.snapshots) {
    final compatiblePrevious =
        previous != null && previous.hasCompatibleFilterProfileWith(snapshot)
        ? previous
        : null;
    Map<String, TrackCounterSnapshot>? previousTracks;
    for (final track in snapshot.tracks) {
      if (track.id.isEmpty || track.playCount <= 0) continue;
      final artist = normalizedNames.putIfAbsent(
        track.artist,
        () => track.artist.trim().toLowerCase().replaceAll(whitespace, ' '),
      );
      if (artist.isEmpty || artist == 'unknown artist') continue;
      final knownDate = firstDates[artist];
      if (knownDate == null && firstDates.containsKey(artist)) {
        continue;
      }
      if (!heardTracksByArtist.putIfAbsent(artist, () => {}).add(track.id)) {
        continue;
      }

      DateTime? earliest;
      final lastPlayed = track.lastPlayedAt;
      if (track.playCount == 1 &&
          lastPlayed != null &&
          !lastPlayed.isAfter(snapshot.capturedAt)) {
        earliest = lastPlayed;
      } else if (compatiblePrevious != null) {
        previousTracks ??= {
          for (final track in compatiblePrevious.tracks) track.id: track,
        };
        if (previousTracks[track.id]?.playCount == 0 &&
            (lastPlayed == null ||
                (!lastPlayed.isBefore(compatiblePrevious.capturedAt) &&
                    !lastPlayed.isAfter(snapshot.capturedAt)))) {
          earliest = compatiblePrevious.capturedAt;
        }
      }

      if (earliest == null ||
          knownDate == null ||
          earliest.isBefore(knownDate)) {
        firstDates[artist] = earliest;
      }
    }
    previous = snapshot;
  }
  return firstDates.values.whereType<DateTime>().toList(growable: false);
}

List<LibraryTrack> _rediscoveryTracks(LibraryOverview overview) {
  final now = overview.generatedAt;
  final ranked = overview.tracksByPlayCount;
  final thresholdIndex = ranked.isEmpty
      ? 0
      : math.min(ranked.length - 1, (ranked.length * 0.65).floor());
  final minimumPlays = ranked.isEmpty
      ? 10
      : math.max(10, ranked[thresholdIndex].playCount);
  final tracks =
      overview.tracks
          .where((track) {
            final lastPlayedAt = track.lastPlayedAt;
            return lastPlayedAt != null &&
                now.difference(lastPlayedAt).inDays >= 90 &&
                track.playCount >= minimumPlays;
          })
          .toList(growable: false)
        ..sort((a, b) {
          final byPlays = b.playCount.compareTo(a.playCount);
          if (byPlays != 0) {
            return byPlays;
          }
          return _compareDateDesc(a.lastPlayedAt, b.lastPlayedAt);
        });
  return List.unmodifiable(tracks);
}

_DiversityScore _diversityScore(LibraryOverview overview) {
  final playsByArtist = <String, int>{};
  for (final track in overview.tracks) {
    playsByArtist[track.artist] =
        (playsByArtist[track.artist] ?? 0) + track.playCount;
  }
  final values = playsByArtist.values.where((value) => value > 0).toList()
    ..sort((a, b) => b.compareTo(a));
  final total = values.fold<int>(0, (sum, value) => sum + value);
  if (values.length <= 1 || total <= 0) {
    return const _DiversityScore(value: 0, topThreeShare: 100);
  }

  var entropy = 0.0;
  for (final value in values) {
    final probability = value / total;
    entropy -= probability * math.log(probability);
  }
  final normalized = entropy / math.log(values.length) * 100;
  final topThree = values.take(3).fold<int>(0, (sum, value) => sum + value);
  return _DiversityScore(
    value: normalized.clamp(0, 100),
    topThreeShare: topThree / total * 100,
  );
}

List<_MilestoneForecast> _milestoneForecasts(
  BuildContext context,
  LibraryOverview overview,
  SnapshotHistory history,
) {
  final pace = _snapshotPace(history);
  if (pace == null || pace.playRatePerDay <= 0) {
    return const [];
  }

  final playTarget = _nextPlayMilestone(overview.totalPlayCount);
  final playDays =
      ((playTarget - overview.totalPlayCount) / pace.playRatePerDay).ceil();
  final listeningTargetSeconds = _nextListeningMilestoneSeconds(
    overview.totalListeningSeconds,
  );
  final listeningDays = pace.listeningSecondsRatePerDay <= 0
      ? null
      : ((listeningTargetSeconds - overview.totalListeningSeconds) /
                pace.listeningSecondsRatePerDay)
            .ceil();

  return [
    _MilestoneForecast(
      icon: Icons.play_arrow_rounded,
      label: _t(
        context,
        '${_numberFormat(context).format(playTarget)} plays',
        '${_numberFormat(context).format(playTarget)}回再生',
        zh: '${_numberFormat(context).format(playTarget)} 次播放',
        ko: '${_numberFormat(context).format(playTarget)}회 재생',
        template: "{0} plays",
        values: () => [_numberFormat(context).format(playTarget)],
      ),
      daysLabel: _daysUntilLabel(context, playDays),
    ),
    if (listeningDays != null)
      _MilestoneForecast(
        icon: Icons.schedule_rounded,
        label: _t(
          context,
          '${_hoursLabel(context, listeningTargetSeconds)} hours',
          '${_hoursLabel(context, listeningTargetSeconds)}時間',
          zh: '${_hoursLabel(context, listeningTargetSeconds)} 小时',
          ko: '${_hoursLabel(context, listeningTargetSeconds)}시간',
          template: "{0} hours",
          values: () => [_hoursLabel(context, listeningTargetSeconds)],
        ),
        daysLabel: _daysUntilLabel(context, listeningDays),
      ),
  ];
}

_BurnoutSummary _burnoutSummary(
  BuildContext context,
  LibraryOverview overview,
  SnapshotHistory history,
) {
  final series = _trackDeltaSeries(history);
  if (series.isEmpty) {
    return _BurnoutSummary(
      description: _t(
        context,
        'Burnout detection appears after several listening records.',
        '聴取記録が増えると聴き飽き傾向を表示します。',
      ),
    );
  }

  final burnoutCandidates =
      series
          .where(
            (track) =>
                track.total >= 3 &&
                track.earlyTotal >= 2 &&
                track.recentTotal == 0 &&
                track.peak >= 2,
          )
          .toList()
        ..sort((a, b) => b.earlyTotal.compareTo(a.earlyTotal));
  final evergreenCandidates =
      series
          .where(
            (track) =>
                track.total >= 3 &&
                track.activeIntervals >=
                    math.max(2, (track.deltas.length / 3).ceil()) &&
                track.recentTotal > 0,
          )
          .toList()
        ..sort((a, b) {
          final byActive = b.activeIntervals.compareTo(a.activeIntervals);
          if (byActive != 0) {
            return byActive;
          }
          return b.total.compareTo(a.total);
        });

  _TrackDeltaSummary? toSummary(_TrackDeltaSeries? value) {
    if (value == null) {
      return null;
    }
    return _TrackDeltaSummary(
      id: value.id,
      title: value.title,
      artist: value.artist,
      playDelta: value.total,
    );
  }

  final burnout = burnoutCandidates.isEmpty ? null : burnoutCandidates.first;
  final evergreen = evergreenCandidates.isEmpty
      ? null
      : evergreenCandidates.first;
  return _BurnoutSummary(
    hasEvidence: true,
    burnoutTrack: toSummary(burnout),
    evergreenTrack: toSummary(evergreen),
    description: burnout == null
        ? _t(
            context,
            'No sharp drop-off detected in the saved period.',
            '保存期間内で急な聴き飽きは検出されていません。',
          )
        : _t(
            context,
            '${burnout.title} cooled after an early spike.',
            '${burnout.title} は急上昇後に落ち着きました。',
            zh: '${burnout.title} 在快速上升后趋于平静。',
            ko: '${burnout.title}은 급상승 후 안정되었습니다.',
            template: "{0} cooled after an early spike.",
            values: () => [burnout.title],
          ),
  );
}

List<_AlbumCompletionValue> _albumCompletionValues(
  BuildContext context,
  LibraryOverview overview,
) {
  final groups = _libraryGroupsForMode(
    context,
    _LibraryBrowseMode.albums,
    overview.tracks,
    _LibrarySortMode.plays,
  );
  final values =
      groups
          .where((group) => group.tracks.isNotEmpty)
          .map(
            (group) => _AlbumCompletionValue(
              title: group.title,
              tracks: group.tracks,
              playedTrackCount: group.tracks
                  .where((track) => track.playCount > 0)
                  .length,
            ),
          )
          .toList()
        ..sort((a, b) {
          final byRatio = b.ratio.compareTo(a.ratio);
          if (byRatio != 0) {
            return byRatio;
          }
          final byTracks = b.totalTrackCount.compareTo(a.totalTrackCount);
          if (byTracks != 0) {
            return byTracks;
          }
          return a.title.compareTo(b.title);
        });
  return List.unmodifiable(values);
}

_SnapshotPace? _snapshotPace(SnapshotHistory history) {
  final snapshots = history.snapshots;
  if (snapshots.length < 2) {
    return null;
  }
  final recent = snapshots.length > 8
      ? snapshots.sublist(snapshots.length - 8)
      : snapshots;
  final first = recent.first;
  final last = recent.last;
  final days = math.max(
    1,
    _localDateOnly(last.capturedAt)
        .difference(_localDateOnly(first.capturedAt))
        .inDays,
  );
  final playDelta = _positiveOverviewDelta(
    last.totalPlayCount,
    first.totalPlayCount,
  );
  final listeningDelta = _positiveOverviewDelta(
    last.totalListeningSeconds,
    first.totalListeningSeconds,
  );
  if (playDelta <= 0 && listeningDelta <= 0) {
    return null;
  }
  return _SnapshotPace(
    playRatePerDay: playDelta / days,
    listeningSecondsRatePerDay: listeningDelta / days,
  );
}

class _SnapshotPace {
  const _SnapshotPace({
    required this.playRatePerDay,
    required this.listeningSecondsRatePerDay,
  });

  final double playRatePerDay;
  final double listeningSecondsRatePerDay;
}

int _nextPlayMilestone(int current) {
  if (current < 1000) {
    return 1000;
  }
  if (current < 10000) {
    return ((current ~/ 1000) + 1) * 1000;
  }
  return ((current ~/ 10000) + 1) * 10000;
}

int _nextListeningMilestoneSeconds(int currentSeconds) {
  final currentHours = currentSeconds / 3600;
  final targetHours = currentHours < 100
      ? 100
      : currentHours < 1000
      ? ((currentHours ~/ 100) + 1) * 100
      : ((currentHours ~/ 1000) + 1) * 1000;
  return (targetHours * 3600).round();
}

String _daysUntilLabel(BuildContext context, int days) {
  if (days <= 0) {
    return _t(context, 'soon', 'まもなく');
  }
  return _t(
    context,
    'about ${_dayCountLabel(context, days)}',
    '約${_dayCountLabel(context, days)}',
    zh: '约${_dayCountLabel(context, days)}',
    ko: '약 ${_dayCountLabel(context, days)}',
    template: "about {0}",
    values: () => [_dayCountLabel(context, days)],
  );
}

List<_TrackDeltaSeries> _trackDeltaSeries(SnapshotHistory history) {
  final snapshots = history.snapshots;
  if (snapshots.length < 3) {
    return const [];
  }
  final ids = <String, _TrackDeltaSeriesBuilder>{};
  for (var index = 1; index < snapshots.length; index++) {
    final previous = {
      for (final track in snapshots[index - 1].tracks) track.id: track,
    };
    for (final current in snapshots[index].tracks) {
      final previousTrack = previous[current.id];
      final delta = previousTrack == null
          ? 0
          : _positiveOverviewDelta(current.playCount, previousTrack.playCount);
      final builder = ids.putIfAbsent(
        current.id,
        () => _TrackDeltaSeriesBuilder(
          id: current.id,
          title: current.title,
          artist: current.artist,
          length: snapshots.length - 1,
        ),
      );
      builder.deltas[index - 1] = delta;
    }
  }
  final values =
      ids.values
          .map((builder) => builder.toValue())
          .where((value) => value.total > 0)
          .toList()
        ..sort((a, b) => b.total.compareTo(a.total));
  return List.unmodifiable(values);
}

class _TrackDeltaSeriesBuilder {
  _TrackDeltaSeriesBuilder({
    required this.id,
    required this.title,
    required this.artist,
    required int length,
  }) : deltas = List<int>.filled(length, 0);

  final String id;
  final String title;
  final String artist;
  final List<int> deltas;

  _TrackDeltaSeries toValue() {
    return _TrackDeltaSeries(
      id: id,
      title: title,
      artist: artist,
      deltas: List.unmodifiable(deltas),
    );
  }
}

int _positiveOverviewDelta(int current, int previous) {
  final delta = current - previous;
  return delta < 0 ? 0 : delta;
}
