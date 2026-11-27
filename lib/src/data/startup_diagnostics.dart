import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../domain/library_load_progress.dart';
import '../domain/music_stats_state.dart';

const startupDiagnosticsKey = 'songbrief_startup_diagnostics_v1';

/// In-memory timing first; persistence is optional and never blocks startup.
class StartupDiagnostics {
  final Stopwatch _clock = Stopwatch()..start();
  final DateTime _startedAt = DateTime.now();
  final List<Map<String, Object?>> _events = [];

  void mark(String name, {int? trackCount}) {
    _events.add({
      'stage': name,
      'elapsedMillis': _clock.elapsedMilliseconds,
      'trackCount': trackCount,
    });
  }

  void progress(LibraryLoadProgress progress) =>
      mark(progress.stage.name, trackCount: progress.trackCount);

  Map<String, Object?> finish({MusicStatsState? stats, required bool success}) {
    mark(success ? 'complete' : 'failed');
    _clock.stop();
    return {
      'formatVersion': 1,
      'scope': 'flutter_startup',
      'startedAt': _startedAt.toIso8601String(),
      'totalMillis': _clock.elapsedMilliseconds,
      'success': success,
      'events': List<Map<String, Object?>>.unmodifiable(_events),
      if (stats != null) ...{
        'libraryTrackCount': stats.overview.totalTracks,
        'snapshotCount': stats.snapshotHistory.snapshots.length,
        'loadedSnapshotTrackCounters': stats.snapshotHistory.snapshots
            .fold<int>(0, (sum, snapshot) => sum + snapshot.tracks.length),
      },
    };
  }
}

Future<void> saveStartupDiagnostic(Map<String, Object?> entry) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    entry['platform'] = kIsWeb ? 'web' : defaultTargetPlatform.name;
    try {
      final package = await PackageInfo.fromPlatform();
      entry['appVersion'] = package.version;
      entry['buildNumber'] = package.buildNumber;
    } on Object {
      // Package metadata is optional, including in widget tests.
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final sizes = await const MethodChannel('app.songbrief/music_library')
            .invokeMapMethod<String, Object?>('snapshotStorageStatistics');
        if (sizes != null) entry['localSnapshotStorage'] = sizes;
      } on Object {
        entry['localSnapshotStorageUnavailable'] = true;
      }
    }
    final ledger = prefs.getString(
      'songbrief_supplemental_listening_history_v1',
    );
    if (ledger != null) {
      entry['localSupplementalHistoryBytes'] = utf8.encode(ledger).length;
    }
    final previous = prefs.getStringList(startupDiagnosticsKey) ?? [];
    final next = [...previous, jsonEncode(entry)];
    await prefs.setStringList(
      startupDiagnosticsKey,
      next.length > 5 ? next.sublist(next.length - 5) : next,
    );
  } on Object {
    // Diagnostics must not affect app startup.
  }
}

Future<String> exportStartupDiagnostics() async {
  final prefs = await SharedPreferences.getInstance();
  final entries = prefs.getStringList(startupDiagnosticsKey) ?? [];
  return entries.isEmpty ? '' : '${entries.join('\n')}\n';
}
