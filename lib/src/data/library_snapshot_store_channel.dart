import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/library_snapshot.dart';
import '../domain/calendar_ranking.dart';
import 'background_platform_call.dart';
import 'library_snapshot_store_base.dart';
import 'private_diagnostics.dart';

class MethodChannelSnapshotStore implements SnapshotStore, PeriodSnapshotStore {
  const MethodChannelSnapshotStore({
    this._channel = const MethodChannel(channelName),
  });

  static const channelName = 'app.songbrief/music_library';

  final MethodChannel _channel;

  @override
  Future<SnapshotHistory> loadHistory() {
    // The detailed history can hold hundreds of thousands of track counters;
    // decoding it on the UI isolate stalls startup animations.
    final channel = _channel;
    return runPlatformCallOffUiIsolate(
      offUiIsolate: () async {
        final timings = _HistoryTimings();
        late SnapshotHistory history;
        try {
          history = await _loadBatchedHistory(
            channel,
            useCompute: false,
            timings: timings,
          );
        } on FormatException {
          await _releaseHistoryCache(channel);
          history = await _decodeLegacyHistory(
            channel,
            timings: timings,
            useCompute: false,
          );
        } on TypeError {
          await _releaseHistoryCache(channel);
          history = await _decodeLegacyHistory(
            channel,
            timings: timings,
            useCompute: false,
          );
        }
        await _recordTiming(
          channel,
          'history_channel_wait',
          timings.channelMillis,
        );
        await _recordTiming(
          channel,
          'history_dart_decode',
          timings.decodeMillis,
        );
        return history;
      },
      onUiIsolate: () => _loadHistoryOnUiIsolate(channel),
      debugName: 'load snapshot history',
    );
  }

  static Future<SnapshotHistory> _loadBatchedHistory(
    MethodChannel channel, {
    required bool useCompute,
    required _HistoryTimings timings,
  }) async {
    var offset = 0;
    String? revision;
    final snapshots = <DailyLibrarySnapshot>[];
    while (true) {
      Uint8List? bytes;
      final channelClock = Stopwatch()..start();
      try {
        bytes = await channel.invokeMethod<Uint8List>(
          'loadLocalSnapshotHistoryBytes',
          {
            'detailedLimit': detailedSnapshotHistoryEntries,
            'offset': offset,
            'batchSize': 16,
            'revision': revision,
            if (privateDiagnosticsEnabled && offset == 0)
              'privateProfile': true,
          },
        );
      } on MissingPluginException {
        throw const FormatException('Native byte history unavailable');
      } on PlatformException {
        throw const FormatException('Native byte history unavailable');
      }
      timings.channelMillis += channelClock.elapsedMilliseconds;
      if (bytes == null) {
        throw const FormatException('Index changed or unavailable');
      }
      final decodeClock = Stopwatch()..start();
      final batch = useCompute && bytes.length >= 32768
          ? await compute(
              _decodeHistoryBytes,
              bytes,
              debugLabel: 'decode snapshot history bytes',
            )
          : _decodeHistoryBytes(bytes);
      timings.decodeMillis += decodeClock.elapsedMilliseconds;
      if (revision != null && batch.revision != revision) {
        throw const FormatException('Snapshot index changed');
      }
      revision = batch.revision;
      snapshots.addAll(batch.history.snapshots);
      if (batch.next == null) break;
      if (batch.history.snapshotCount == 0 ||
          batch.next != offset + batch.history.snapshotCount) {
        throw const FormatException('Invalid snapshot batch offset');
      }
      offset = batch.next!;
    }
    snapshots.sort((a, b) => a.dateKey.compareTo(b.dateKey));
    return SnapshotHistory(snapshots: List.unmodifiable(snapshots));
  }

  static Future<List<Object?>> _loadRawHistory(MethodChannel channel) async {
    final rawSnapshots = await channel.invokeListMethod<Object?>(
      'loadLocalSnapshotHistory',
      {
        'detailedLimit': detailedSnapshotHistoryEntries,
        if (privateDiagnosticsEnabled) 'privateProfile': true,
      },
    );
    return rawSnapshots ?? const <Object?>[];
  }

  static Future<SnapshotHistory> _loadHistoryOnUiIsolate(
    MethodChannel channel,
  ) async {
    final timings = _HistoryTimings();
    late final SnapshotHistory history;
    try {
      history = await _loadBatchedHistory(
        channel,
        useCompute: true,
        timings: timings,
      );
    } on FormatException {
      await _releaseHistoryCache(channel);
      history = await _decodeLegacyHistory(
        channel,
        timings: timings,
        useCompute: true,
      );
    } on TypeError {
      await _releaseHistoryCache(channel);
      history = await _decodeLegacyHistory(
        channel,
        timings: timings,
        useCompute: true,
      );
    }
    await _recordTiming(channel, 'history_channel_wait', timings.channelMillis);
    await _recordTiming(channel, 'history_dart_decode', timings.decodeMillis);
    return history;
  }

  static Future<void> _releaseHistoryCache(MethodChannel channel) async {
    try {
      await channel.invokeMethod<void>('releaseLocalSnapshotHistoryBytes');
    } on Object {
      // The legacy native implementation has no byte-history cache.
    }
  }

  static Future<SnapshotHistory> _decodeLegacyHistory(
    MethodChannel channel, {
    required _HistoryTimings timings,
    required bool useCompute,
  }) async {
    final channelClock = Stopwatch()..start();
    final values = await _loadRawHistory(channel);
    timings.channelMillis += channelClock.elapsedMilliseconds;
    final decodeClock = Stopwatch()..start();
    final result = useCompute && _shouldDecodeSnapshotHistoryInIsolate(values)
        ? await compute(
            _decodeSnapshotHistory,
            values,
            debugLabel: 'decode snapshot history',
          )
        : _decodeSnapshotHistory(values);
    timings.decodeMillis += decodeClock.elapsedMilliseconds;
    return result;
  }

  static Future<void> _recordTiming(
    MethodChannel channel,
    String stage,
    int millis,
  ) async {
    if (!privateDiagnosticsEnabled) return;
    try {
      await channel.invokeMethod<void>('recordHistoryDiagnostic', {
        'stage': stage,
        'durationMillis': millis,
      });
    } on Object {
      // Profiling cannot interfere with loading history.
    }
  }

  @override
  Future<SnapshotHistory> loadPeriodHistory(CalendarPeriod period) {
    final channel = _channel;
    final from = period.start;
    final to = period.endExclusive;
    final startKey = snapshotDateKey(
      DateTime(from.year, from.month, from.day - 2),
    );
    final endKey = snapshotDateKey(DateTime(to.year, to.month, to.day + 2));
    Future<SnapshotHistory> read({required bool useCompute}) async {
      var offset = 0;
      String? revision;
      final snapshots = <DailyLibrarySnapshot>[];
      while (true) {
        final bytes = await channel.invokeMethod<Uint8List>(
          'loadLocalSnapshotPeriodBytes',
          {
            'startKey': startKey,
            'endKey': endKey,
            'offset': offset,
            'batchSize': 16,
            'revision': revision,
          },
        );
        if (bytes == null) {
          throw const FormatException(
            'Selected snapshot period changed or is unavailable',
          );
        }
        final batch = useCompute
            ? await compute(
                _decodePeriodHistoryBytes,
                bytes,
                debugLabel: 'decode period snapshot history',
              )
            : _decodePeriodHistoryBytes(bytes);
        if (revision != null && batch.revision != revision) {
          throw const FormatException('Selected snapshot period changed');
        }
        revision = batch.revision;
        snapshots.addAll(batch.history.snapshots);
        if (batch.next == null) break;
        if (batch.history.snapshotCount == 0 ||
            batch.next != offset + batch.history.snapshotCount) {
          throw const FormatException('Invalid snapshot period offset');
        }
        offset = batch.next!;
      }
      snapshots.sort((a, b) => a.dateKey.compareTo(b.dateKey));
      return SnapshotHistory(snapshots: List.unmodifiable(snapshots));
    }

    return runPlatformCallOffUiIsolate(
      offUiIsolate: () => read(useCompute: false),
      onUiIsolate: () => read(useCompute: true),
      debugName: 'load selected snapshot period',
    );
  }

  @override
  Future<void> writeSnapshot(DailyLibrarySnapshot snapshot) async {
    await _requireSuccess('writeLocalSnapshot', <String, Object?>{
      'snapshot': snapshot.toJson(),
    });
  }

  @override
  Future<void> deleteSnapshotsOlderThan(DateTime cutoff) async {
    await _requireSuccess('deleteLocalSnapshots', <String, Object?>{
      'olderThanDateKey': snapshotDateKey(cutoff),
    });
  }

  @override
  Future<void> clearHistory() async {
    await _requireSuccess('clearLocalSnapshotHistory');
  }

  Future<void> _requireSuccess(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    final succeeded = await _channel.invokeMethod<bool>(method, arguments);
    if (succeeded != true) {
      throw PlatformException(
        code: 'snapshot_store_failed',
        message: 'The native snapshot store could not complete $method.',
      );
    }
  }
}

const _snapshotDecodeIsolateThreshold = 64;
const _snapshotTrackDecodeIsolateThreshold = 700;

bool _shouldDecodeSnapshotHistoryInIsolate(List<Object?> rawSnapshots) {
  if (rawSnapshots.length >= _snapshotDecodeIsolateThreshold) return true;

  var detailedTrackCount = 0;
  for (final rawSnapshot in rawSnapshots) {
    if (rawSnapshot is! Map<Object?, Object?>) continue;
    final tracks = rawSnapshot['tracks'];
    if (tracks is! List) continue;
    detailedTrackCount += tracks.length;
    if (detailedTrackCount >= _snapshotTrackDecodeIsolateThreshold) {
      return true;
    }
  }
  return false;
}

SnapshotHistory _decodeSnapshotHistory(List<Object?> rawSnapshots) {
  final snapshots =
      rawSnapshots
          .whereType<Map<Object?, Object?>>()
          .map(
            (snapshot) =>
                DailyLibrarySnapshot.fromJson(snapshot.cast<String, Object?>()),
          )
          .where((snapshot) => snapshot.dateKey.isNotEmpty)
          .toList(growable: false)
        ..sort((a, b) => a.dateKey.compareTo(b.dateKey));
  return SnapshotHistory(snapshots: List.unmodifiable(snapshots));
}

class _HistoryTimings {
  int channelMillis = 0;
  int decodeMillis = 0;
}

class _HistoryBatch {
  const _HistoryBatch(this.revision, this.next, this.history);
  final String revision;
  final int? next;
  final SnapshotHistory history;
}

_HistoryBatch _decodePeriodHistoryBytes(Uint8List bytes) =>
    _decodeHistoryBytes(bytes, strictPeriod: true);

_HistoryBatch _decodeHistoryBytes(
  Uint8List bytes, {
  bool strictPeriod = false,
}) {
  final Object? decoded = utf8.decoder.fuse(json.decoder).convert(bytes);
  if (decoded is! Map<String, dynamic> ||
      decoded['dates'] is! List ||
      decoded['snapshots'] is! List ||
      decoded['revision'] is! String ||
      (decoded['next'] != null && decoded['next'] is! int)) {
    throw const FormatException('Invalid snapshot history envelope');
  }
  final dates = decoded['dates'] as List;
  final snapshots = decoded['snapshots'] as List;
  if (dates.length != snapshots.length) {
    throw const FormatException('Snapshot count mismatch');
  }
  for (var i = 0; i < dates.length; i++) {
    final snapshot = snapshots[i];
    if (dates[i] is! String ||
        snapshot is! Map<String, dynamic> ||
        snapshot['dateKey'] != dates[i]) {
      throw const FormatException('Snapshot date mismatch');
    }
  }
  return _HistoryBatch(
    decoded['revision'] as String,
    decoded['next'] as int?,
    strictPeriod
        ? SnapshotHistory(
            snapshots: List.unmodifiable([
              for (final raw in snapshots)
                decodeCalendarPeriodSnapshot(
                  (raw as Map).cast<String, Object?>(),
                ),
            ]),
          )
        : _decodeSnapshotHistory(snapshots),
  );
}
