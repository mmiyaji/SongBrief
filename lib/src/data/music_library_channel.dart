import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/library_track.dart';
import '../domain/music_library_authorization.dart';
import 'background_platform_call.dart';

bool get usesAndroidListening => !kIsWeb && Platform.isAndroid;

abstract class MusicLibraryClient {
  Future<MusicLibraryAuthorizationStatus> authorizationStatus();

  Future<MusicLibraryAuthorizationStatus> requestAuthorization();

  Future<bool> openAppSettings();

  Future<List<LibraryTrack>> fetchTracks();

  Future<MusicPlaybackSnapshot?> currentPlayback();

  Stream<MusicPlaybackSnapshot> playbackEvents();

  Future<Uint8List?> fetchArtwork(String trackId, {required int size});

  Future<String?> fetchLyrics(String trackId) async => null;

  Future<void> playTrack(String trackId);

  Future<void> play();

  Future<void> pause();

  Future<void> skipToNext();

  Future<void> skipToPrevious();

  Future<void> scheduleSnapshotRefresh();

  Future<void> rescheduleSnapshotRefresh() => scheduleSnapshotRefresh();

  Future<SnapshotRefreshDiagnostics> snapshotRefreshDiagnostics() async {
    return const SnapshotRefreshDiagnostics.unsupported();
  }

  Future<String?> exportSnapshotRefreshLogs() async => null;

  Future<SnapshotSyncResult> syncSnapshotHistory();

  Future<SnapshotSyncResult> deleteCloudSnapshots({String? olderThanDateKey});
}

/// Optional capability, so older and test clients remain compatible.
abstract interface class RecentlyPlayedMusicLibraryClient {
  Future<List<LibraryTrack>> fetchRecentlyPlayedTracks();
}

class PlatformMusicLibraryClient
    implements MusicLibraryClient, RecentlyPlayedMusicLibraryClient {
  const PlatformMusicLibraryClient();

  static const MethodChannel _channel = MethodChannel(
    'app.songbrief/music_library',
  );
  static const EventChannel _playbackEvents = EventChannel(
    'app.songbrief/music_playback',
  );

  @override
  Future<MusicLibraryAuthorizationStatus> authorizationStatus() async {
    final status = await _channel.invokeMethod<Object?>('authorizationStatus');
    return MusicLibraryAuthorizationStatus.fromPlatformValue(status);
  }

  @override
  Future<MusicLibraryAuthorizationStatus> requestAuthorization() async {
    final status = await _channel.invokeMethod<Object?>('requestAuthorization');
    return MusicLibraryAuthorizationStatus.fromPlatformValue(status);
  }

  @override
  Future<bool> openAppSettings() async {
    return await _channel.invokeMethod<bool>('openAppSettings') ?? false;
  }

  @override
  Future<List<LibraryTrack>> fetchTracks() {
    return runPlatformCallOffUiIsolate(
      offUiIsolate: _fetchTracksOffUiIsolate,
      onUiIsolate: _fetchTracksOnUiIsolate,
      debugName: 'fetch music library',
    );
  }

  static Future<List<LibraryTrack>> _fetchTracksOffUiIsolate() async {
    final rawTracks = await _channel.invokeMethod<List<Object?>>('fetchTracks');
    return _decodePlatformTracks(rawTracks ?? const <Object?>[]);
  }

  static Future<List<LibraryTrack>> _fetchTracksOnUiIsolate() async {
    final rawTracks = await _channel.invokeMethod<List<Object?>>('fetchTracks');
    final values = rawTracks ?? const <Object?>[];
    if (values.length >= _trackDecodeIsolateThreshold) {
      return compute(
        _decodePlatformTracks,
        values,
        debugLabel: 'decode music library',
      );
    }
    return _decodePlatformTracks(values);
  }

  @override
  Future<List<LibraryTrack>> fetchRecentlyPlayedTracks() async {
    final rawTracks = await _channel.invokeMethod<List<Object?>>(
      'fetchRecentlyPlayedTracks',
    );
    return (rawTracks ?? const <Object?>[])
        .whereType<Map<Object?, Object?>>()
        .map(LibraryTrack.fromPlatformMap)
        .map((track) => track.copyWith(playCount: 0, skipCount: 0))
        .toList(growable: false);
  }

  @override
  Future<MusicPlaybackSnapshot?> currentPlayback() async {
    final rawPlayback = await _channel.invokeMethod<Object?>('currentPlayback');
    return MusicPlaybackSnapshot.fromPlatformValue(rawPlayback);
  }

  @override
  Stream<MusicPlaybackSnapshot> playbackEvents() {
    return _playbackEvents
        .receiveBroadcastStream()
        .map(MusicPlaybackSnapshot.fromPlatformValue)
        .where((snapshot) => snapshot != null)
        .cast<MusicPlaybackSnapshot>();
  }

  @override
  Future<Uint8List?> fetchArtwork(String trackId, {required int size}) async {
    return _channel.invokeMethod<Uint8List>('fetchArtwork', {
      'id': trackId,
      'size': size,
    });
  }

  @override
  Future<String?> fetchLyrics(String trackId) {
    return _channel.invokeMethod<String>('fetchLyrics', {'id': trackId});
  }

  @override
  Future<void> playTrack(String trackId) {
    return _channel.invokeMethod<void>('playTrack', {'id': trackId});
  }

  @override
  Future<void> play() {
    return _channel.invokeMethod<void>('play');
  }

  @override
  Future<void> pause() {
    return _channel.invokeMethod<void>('pause');
  }

  @override
  Future<void> skipToNext() {
    return _channel.invokeMethod<void>('skipToNext');
  }

  @override
  Future<void> skipToPrevious() {
    return _channel.invokeMethod<void>('skipToPrevious');
  }

  @override
  Future<void> scheduleSnapshotRefresh() {
    return _channel.invokeMethod<void>('scheduleSnapshotRefresh');
  }

  @override
  Future<void> rescheduleSnapshotRefresh() {
    return _channel.invokeMethod<void>('scheduleSnapshotRefresh', {
      'replaceExisting': true,
    });
  }

  @override
  Future<SnapshotRefreshDiagnostics> snapshotRefreshDiagnostics() async {
    final payload = await _channel.invokeMethod<Object?>(
      'snapshotRefreshDiagnostics',
    );
    return SnapshotRefreshDiagnostics.fromPlatformValue(payload);
  }

  @override
  Future<String?> exportSnapshotRefreshLogs() {
    return _channel.invokeMethod<String>('exportSnapshotRefreshLogs');
  }

  @override
  Future<SnapshotSyncResult> syncSnapshotHistory() async {
    final payload = await _channel.invokeMethod<Object?>('syncSnapshotHistory');
    return SnapshotSyncResult.fromPlatformValue(payload);
  }

  @override
  Future<SnapshotSyncResult> deleteCloudSnapshots({
    String? olderThanDateKey,
  }) async {
    final payload = await _channel.invokeMethod<Object?>(
      'deleteCloudSnapshots',
      {'olderThanDateKey': ?olderThanDateKey},
    );
    return SnapshotSyncResult.fromPlatformValue(payload);
  }
}

const _trackDecodeIsolateThreshold = 700;

List<LibraryTrack> _decodePlatformTracks(List<Object?> rawTracks) {
  return rawTracks
      .whereType<Map<Object?, Object?>>()
      .map(LibraryTrack.fromPlatformMap)
      .toList(growable: false);
}

enum SnapshotBackgroundRefreshAvailability {
  available,
  denied,
  restricted,
  unsupported;

  static SnapshotBackgroundRefreshAvailability fromPlatformValue(
    Object? value,
  ) {
    return switch (value) {
      'available' => SnapshotBackgroundRefreshAvailability.available,
      'denied' => SnapshotBackgroundRefreshAvailability.denied,
      'restricted' => SnapshotBackgroundRefreshAvailability.restricted,
      _ => SnapshotBackgroundRefreshAvailability.unsupported,
    };
  }
}

class SnapshotRefreshDiagnostics {
  const SnapshotRefreshDiagnostics({
    required this.availability,
    required this.intervalHours,
    required this.detailedLoggingEnabled,
    required this.retentionDays,
    required this.logFileCount,
    required this.logBytes,
    this.recentEvents = const [],
    this.nextEarliestBeginAt,
    this.lastEvent,
    this.lastEventAt,
    this.lastTaskStartedAt,
    this.lastSuccessfulCaptureAt,
  });

  const SnapshotRefreshDiagnostics.unsupported()
    : availability = SnapshotBackgroundRefreshAvailability.unsupported,
      intervalHours = 6,
      detailedLoggingEnabled = false,
      retentionDays = 14,
      logFileCount = 0,
      logBytes = 0,
      recentEvents = const [],
      nextEarliestBeginAt = null,
      lastEvent = null,
      lastEventAt = null,
      lastTaskStartedAt = null,
      lastSuccessfulCaptureAt = null;

  final SnapshotBackgroundRefreshAvailability availability;
  final int intervalHours;
  final bool detailedLoggingEnabled;
  final int retentionDays;
  final int logFileCount;
  final int logBytes;
  final List<SnapshotRefreshEvent> recentEvents;
  final DateTime? nextEarliestBeginAt;
  final String? lastEvent;
  final DateTime? lastEventAt;
  final DateTime? lastTaskStartedAt;
  final DateTime? lastSuccessfulCaptureAt;

  bool get hasLogs => logFileCount > 0 && logBytes > 0;

  static SnapshotRefreshDiagnostics fromPlatformValue(Object? value) {
    if (value is! Map<Object?, Object?>) {
      return const SnapshotRefreshDiagnostics.unsupported();
    }
    DateTime? dateFromMillis(Object? raw) {
      final millis = switch (raw) {
        int value => value,
        num value when value.isFinite => value.toInt(),
        _ => null,
      };
      return millis == null || millis < 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(millis);
    }

    int nonNegativeIntValue(String key, int fallback) {
      final raw = value[key];
      final parsed = switch (raw) {
        int value => value,
        num value when value.isFinite => value.toInt(),
        _ => fallback,
      };
      return parsed < 0 ? fallback : parsed;
    }

    final retentionDays = nonNegativeIntValue('retentionDays', 14);
    final lastEvent = value['lastEvent'];
    final recentEvents = switch (value['recentEvents']) {
      final List<Object?> entries =>
        entries
            .map(SnapshotRefreshEvent.fromPlatformValue)
            .whereType<SnapshotRefreshEvent>()
            .toList(growable: false),
      _ => const <SnapshotRefreshEvent>[],
    };

    return SnapshotRefreshDiagnostics(
      availability: SnapshotBackgroundRefreshAvailability.fromPlatformValue(
        value['availability'],
      ),
      intervalHours: 6,
      detailedLoggingEnabled: value['detailedLoggingEnabled'] == true,
      retentionDays: retentionDays == 0 ? 14 : retentionDays,
      logFileCount: nonNegativeIntValue('logFileCount', 0),
      logBytes: nonNegativeIntValue('logBytes', 0),
      recentEvents: recentEvents,
      nextEarliestBeginAt: dateFromMillis(value['nextEarliestBeginAtMillis']),
      lastEvent: lastEvent is String ? lastEvent : null,
      lastEventAt: dateFromMillis(value['lastEventAtMillis']),
      lastTaskStartedAt: dateFromMillis(value['lastTaskStartedAtMillis']),
      lastSuccessfulCaptureAt: dateFromMillis(
        value['lastSuccessfulCaptureAtMillis'],
      ),
    );
  }
}

class SnapshotRefreshEvent {
  const SnapshotRefreshEvent({required this.event, required this.at});

  final String event;
  final DateTime at;

  static SnapshotRefreshEvent? fromPlatformValue(Object? value) {
    if (value is! Map<Object?, Object?>) {
      return null;
    }
    final event = value['event'];
    final rawMillis = value['timestampMillis'];
    final millis = switch (rawMillis) {
      int value => value,
      num value when value.isFinite => value.toInt(),
      _ => null,
    };
    if (event is! String || event.isEmpty || millis == null || millis < 0) {
      return null;
    }
    return SnapshotRefreshEvent(
      event: event,
      at: DateTime.fromMillisecondsSinceEpoch(millis),
    );
  }
}

enum SnapshotSyncStatus {
  synced,
  unchanged,
  partial,
  disabled,
  noAccount,
  unavailable,
  error;

  static SnapshotSyncStatus fromPlatformValue(Object? value) {
    return switch (value) {
      'synced' => SnapshotSyncStatus.synced,
      'unchanged' => SnapshotSyncStatus.unchanged,
      'partial' => SnapshotSyncStatus.partial,
      'disabled' => SnapshotSyncStatus.disabled,
      'noAccount' => SnapshotSyncStatus.noAccount,
      'unavailable' => SnapshotSyncStatus.unavailable,
      _ => SnapshotSyncStatus.error,
    };
  }
}

class SnapshotSyncResult {
  const SnapshotSyncResult({
    required this.status,
    this.downloaded = 0,
    this.uploaded = 0,
    this.deleted = 0,
    this._localDeletionCompleted,
  });

  final SnapshotSyncStatus status;
  final int downloaded;
  final int uploaded;
  final int deleted;
  final bool? _localDeletionCompleted;

  bool get changedLocally => downloaded > 0 || deleted > 0;

  /// Local and cloud deletion both finished.
  bool get deletionCompleted =>
      status == SnapshotSyncStatus.synced ||
      status == SnapshotSyncStatus.unchanged;

  /// Local history was deleted even if the cloud push is deferred (for example
  /// no iCloud account). Falls back to [deletionCompleted] when the platform
  /// does not report it.
  bool get localDeletionCompleted =>
      _localDeletionCompleted ?? deletionCompleted;

  static SnapshotSyncResult fromPlatformValue(Object? value) {
    if (value is! Map) {
      return const SnapshotSyncResult(status: SnapshotSyncStatus.error);
    }
    final localDeletion = value['localDeletionCompleted'];
    return SnapshotSyncResult(
      status: SnapshotSyncStatus.fromPlatformValue(value['status']),
      downloaded: _readCount(value['downloaded']),
      uploaded: _readCount(value['uploaded']),
      deleted: _readCount(value['deleted']),
      localDeletionCompleted: localDeletion is bool ? localDeletion : null,
    );
  }

  static int _readCount(Object? value) {
    if (value is int && value > 0) {
      return value;
    }
    return 0;
  }
}

class MusicPlaybackSnapshot {
  const MusicPlaybackSnapshot({
    this.trackId,
    this.trackIdIsLibraryId = false,
    required this.isPlaying,
    this.track,
  });

  final String? trackId;
  final bool trackIdIsLibraryId;
  final bool isPlaying;

  /// The player's own description of the current song, which also covers
  /// songs streamed from Apple Music that are not in the library.
  final LibraryTrack? track;

  static MusicPlaybackSnapshot? fromPlatformValue(Object? value) {
    if (value is! Map) {
      return null;
    }

    final rawTrackId = value['trackId'];
    final trackId = rawTrackId is String && rawTrackId.trim().isNotEmpty
        ? rawTrackId.trim()
        : null;
    final rawTitle = value['title'];
    final title = rawTitle is String ? rawTitle.trim() : '';
    final rawArtist = value['artist'];
    final artist = rawArtist is String ? rawArtist.trim() : '';
    final rawAlbum = value['albumTitle'];
    final rawDuration = value['durationSeconds'];
    final rawStoreId = value['appleMusicStoreId'];
    final storeId = rawStoreId is String
        ? validAppleMusicCatalogId(rawStoreId)
        : null;
    return MusicPlaybackSnapshot(
      trackId: trackId,
      // The native bridge only includes trackId for a real MPMediaItem
      // persistent ID. Keep the explicit override for other platform clients
      // and fixtures, while inferring native identity for older bridge builds.
      trackIdIsLibraryId: value['trackIdIsLibraryId'] is bool
          ? value['trackIdIsLibraryId'] as bool
          : trackId != null,
      isPlaying: value['isPlaying'] == true,
      track: title.isEmpty
          ? null
          : LibraryTrack(
              id:
                  trackId ??
                  (storeId == null
                      ? 'now-playing:$title|$artist'
                      : 'musickit:$storeId'),
              appleMusicStoreId: storeId,
              title: title,
              artist: artist.isEmpty ? 'Unknown Artist' : artist,
              albumTitle: rawAlbum is String && rawAlbum.trim().isNotEmpty
                  ? rawAlbum.trim()
                  : 'Unknown Album',
              duration: Duration(seconds: rawDuration is int ? rawDuration : 0),
              playCount: 0,
              skipCount: 0,
              isCloudItem: true,
            ),
    );
  }
}
