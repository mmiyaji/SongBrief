import '../domain/library_snapshot.dart';
import '../domain/calendar_ranking.dart';

/// Optional bounded read contract; existing fixture implementations remain valid.
abstract interface class PeriodSnapshotStore {
  Future<SnapshotHistory> loadPeriodHistory(CalendarPeriod period);
}

abstract interface class SnapshotStore {
  Future<SnapshotHistory> loadHistory();

  Future<void> writeSnapshot(DailyLibrarySnapshot snapshot);

  Future<void> deleteSnapshotsOlderThan(DateTime cutoff);

  Future<void> clearHistory();
}
