import Foundation
import SwiftUI
import UIKit
import WidgetKit

// Native widget localization follows the extension's bundle localization,
// not the Flutter language preference. Dynamic copy uses explicit format
// keys and positional string arguments; user song titles remain untouched.
private enum WidgetCopy: String {
  case listening = "widget.listening"
  case window = "widget.window"
  case windowDays = "widget.windowDays"
  case topSong = "widget.topSong"
  case locked = "widget.locked"
  case recordedDays = "widget.recordedDays"
  case plays = "widget.plays"
  case play = "widget.play"
  case comparisonShort = "widget.comparisonShort"
  case dailyGains = "widget.dailyGains"
  case trendUnavailable = "widget.trendUnavailable"
  case trendAccessibility = "widget.trendAccessibility"
  case openApp = "widget.openApp"
  case latestDescription = "widget.latestDescription"
  case weeklySummary = "widget.weeklySummary"
  case recent7Days = "widget.recent7Days"
  case previous7Days = "widget.previous7Days"
  case recorded7Days = "widget.recorded7Days"
  case openSongBriefRecords = "widget.openSongBriefRecords"
  case today = "widget.today"
  case comparisonUnavailable = "widget.comparisonUnavailable"
  case matchingProfileRequired = "widget.matchingProfileRequired"
  case sinceYesterday = "widget.sinceYesterday"
  case recordedToday = "widget.recordedToday"
  case previousDayRequired = "widget.previousDayRequired"
  case waitingToday = "widget.waitingToday"
  case lastRecord = "widget.lastRecord"
  case openSongBriefRecord = "widget.openSongBriefRecord"
  case weeklyTitle = "widget.weeklyTitle"
  case weeklyDescription = "widget.weeklyDescription"
  case todayTitle = "widget.todayTitle"
  case todayDescription = "widget.todayDescription"
  case hours = "widget.hours"
}

private func localized(_ key: WidgetCopy, _ arguments: String...) -> String {
  let format = Bundle.main.localizedString(forKey: key.rawValue, value: nil, table: "Widget")
  guard !arguments.isEmpty else { return format }
  return String(format: format, locale: Locale.current, arguments: arguments.map { $0 as CVarArg })
}

private func hours(_ seconds: Int) -> String {
  let value = String(format: "%.1f", locale: Locale.current, Double(seconds) / 3600)
  return localized(.hours, value)
}

private let suiteName = "group.app.songbrief.songbrief"
private let summaryKey = "songbrief.widget.summary.v1"
private let privacyLockedKey = "songbrief.widget.privacyLocked.v1"

private var songBriefGregorianCalendar: Calendar {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .current
  calendar.locale = Locale(identifier: "en_US_POSIX")
  return calendar
}

struct SongBriefWidgetEntry: TimelineEntry {
  let date: Date
  let summary: SongBriefWidgetSummary?
}

struct SongBriefWidgetSummary {
  let latestCapturedAt: Date
  let snapshotCount: Int
  let hasComparableDelta: Bool
  let playDelta: Int
  let listeningSecondsDelta: Int
  let observedDays: Int
  let dailyPlayDeltas: [SongBriefWidgetDailyPlayDelta]
  let recent7PlayDelta: Int
  let previous7PlayDelta: Int
  let recent7ListeningSecondsDelta: Int
  let recent7ObservedDays: Int
  let previous7ObservedDays: Int
  let topTrackTitle: String?
  let topTrackArtist: String?
  let topTrackPlayDelta: Int
  let topTrackHidden: Bool

  init?(dictionary: [String: Any], privacyLocked: Bool = false) {
    guard let capturedAtMillis = Self.int(dictionary["latestCapturedAtMillis"]) else {
      return nil
    }
    latestCapturedAt = Date(timeIntervalSince1970: Double(capturedAtMillis) / 1000)
    snapshotCount = Self.int(dictionary["snapshotCount"]) ?? 0
    hasComparableDelta = Self.bool(dictionary["hasComparableDelta"]) ?? (snapshotCount >= 2)
    playDelta = Self.int(dictionary["playDelta"]) ?? 0
    listeningSecondsDelta = Self.int(dictionary["listeningSecondsDelta"]) ?? 0
    observedDays = Self.int(dictionary["observedDays"]) ?? 0
    dailyPlayDeltas = (dictionary["dailyPlayDeltas"] as? [[String: Any]] ?? [])
      .compactMap(SongBriefWidgetDailyPlayDelta.init(dictionary:))
    recent7PlayDelta = Self.int(dictionary["recent7PlayDelta"]) ?? 0
    previous7PlayDelta = Self.int(dictionary["previous7PlayDelta"]) ?? 0
    recent7ListeningSecondsDelta =
      Self.int(dictionary["recent7ListeningSecondsDelta"]) ?? 0
    recent7ObservedDays = Self.int(dictionary["recent7ObservedDays"]) ?? 0
    previous7ObservedDays = Self.int(dictionary["previous7ObservedDays"]) ?? 0
    // Hide the track whenever either the summary or the lock mirror says the
    // app is locked, even if an older summary still carries a title.
    topTrackHidden =
      privacyLocked || (Self.bool(dictionary["topTrackHidden"]) ?? false)
    topTrackTitle = topTrackHidden ? nil : dictionary["topTrackTitle"] as? String
    topTrackArtist = topTrackHidden ? nil : dictionary["topTrackArtist"] as? String
    topTrackPlayDelta = Self.int(dictionary["topTrackPlayDelta"]) ?? 0
  }

  private static func int(_ value: Any?) -> Int? {
    if let value = value as? Int { return value }
    if let value = value as? NSNumber { return value.intValue }
    return nil
  }

  private static func bool(_ value: Any?) -> Bool? {
    if let value = value as? Bool { return value }
    if let value = value as? NSNumber { return value.boolValue }
    return nil
  }
}

struct SongBriefWidgetDailyPlayDelta: Identifiable {
  let dateKey: String
  let playDelta: Int
  let listeningSecondsDelta: Int
  let hasData: Bool

  var id: String { dateKey }

  init?(dictionary: [String: Any]) {
    guard let dateKey = dictionary["dateKey"] as? String else {
      return nil
    }
    self.dateKey = dateKey
    if let value = dictionary["playDelta"] as? Int {
      playDelta = value
    } else {
      playDelta = (dictionary["playDelta"] as? NSNumber)?.intValue ?? 0
    }
    if let value = dictionary["listeningSecondsDelta"] as? Int {
      listeningSecondsDelta = value
    } else {
      listeningSecondsDelta =
        (dictionary["listeningSecondsDelta"] as? NSNumber)?.intValue ?? 0
    }
    if let value = dictionary["hasData"] as? Bool {
      hasData = value
    } else {
      hasData = (dictionary["hasData"] as? NSNumber)?.boolValue ?? false
    }
  }

  var dayLabel: String {
    guard let day = dateKey.split(separator: "-").last else {
      return ""
    }
    return String(Int(day) ?? 0)
  }
}

struct SongBriefWidgetProvider: TimelineProvider {
  func placeholder(in context: Context) -> SongBriefWidgetEntry {
    SongBriefWidgetEntry(date: Date(), summary: nil)
  }

  func getSnapshot(
    in context: Context,
    completion: @escaping (SongBriefWidgetEntry) -> Void
  ) {
    completion(entry())
  }

  func getTimeline(
    in context: Context,
    completion: @escaping (Timeline<SongBriefWidgetEntry>) -> Void
  ) {
    let current = entry()
    let nextRefresh = songBriefGregorianCalendar.date(
      byAdding: .hour,
      value: 1,
      to: Date()
    ) ?? Date()
    completion(Timeline(entries: [current], policy: .after(nextRefresh)))
  }

  private func entry() -> SongBriefWidgetEntry {
    let defaults = UserDefaults(suiteName: suiteName)
    let dictionary = defaults?.dictionary(forKey: summaryKey)
    let privacyLocked = defaults?.bool(forKey: privacyLockedKey) ?? false
    return SongBriefWidgetEntry(
      date: Date(),
      summary: dictionary.flatMap {
        SongBriefWidgetSummary(dictionary: $0, privacyLocked: privacyLocked)
      }
    )
  }
}

struct SongBriefWidgetEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SongBriefWidgetEntry

  var body: some View {
    widgetBackground {
      if let summary = entry.summary {
        content(summary)
      } else {
        emptyContent
      }
    }
  }

  @ViewBuilder
  private func content(_ summary: SongBriefWidgetSummary) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label("SongBrief", systemImage: "music.note.list")
          .font(.headline.weight(.bold))
        Spacer(minLength: 4)
        Text(summary.latestCapturedAt, style: .date)
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary)
      }

      if family == .systemMedium {
        HStack(alignment: .bottom, spacing: 14) {
          playDelta(summary, size: 30)
            .frame(maxWidth: 105, alignment: .leading)
          dailyTrend(summary.dailyPlayDeltas)
        }

        HStack(spacing: 18) {
          metric(
            localized(.listening),
            value: summary.hasComparableDelta
              ? hours(summary.listeningSecondsDelta)
              : "—"
          )
          metric(
            localized(.window),
            value: summary.hasComparableDelta
              ? localized(.windowDays, String(summary.observedDays))
              : "—"
          )
          if summary.hasComparableDelta, summary.topTrackHidden {
            VStack(alignment: .leading, spacing: 2) {
              Text(localized(.topSong))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
              Text(localized(.locked))
                .font(.caption.weight(.bold))
                .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          } else if summary.hasComparableDelta, let title = summary.topTrackTitle {
            VStack(alignment: .leading, spacing: 2) {
              Text(localized(.topSong))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
              Text(title)
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .privacySensitive()
              Text("+\(summary.topTrackPlayDelta)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          } else {
            metric(localized(.topSong), value: "—")
          }
        }
      } else {
        playDelta(summary, size: 32)
        Text(localized(.recordedDays, String(summary.snapshotCount)))
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
      }
    }
  }

  private func playDelta(
    _ summary: SongBriefWidgetSummary,
    size: CGFloat
  ) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Text(summary.hasComparableDelta ? "+\(summary.playDelta)" : "—")
        .font(.system(size: size, weight: .black, design: .rounded))
        .foregroundStyle(Color(red: 0.08, green: 0.56, blue: 0.48))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(
        summary.hasComparableDelta
          ? localized(summary.playDelta == 1 ? .play : .plays)
          : localized(.comparisonShort)
      )
        .font(.caption.weight(.bold))
        .foregroundStyle(.secondary)
        .minimumScaleFactor(0.8)
    }
  }

  private func dailyTrend(
    _ values: [SongBriefWidgetDailyPlayDelta]
  ) -> some View {
    let maximum = max(
      values.filter(\.hasData).map(\.playDelta).max() ?? 0,
      1
    )
    let hasTrend = values.contains(where: \.hasData)

    return VStack(alignment: .leading, spacing: 4) {
      Text(localized(.dailyGains))
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)

      if hasTrend {
        HStack(alignment: .bottom, spacing: 4) {
          ForEach(values) { value in
            VStack(spacing: 2) {
              Spacer(minLength: 0)
              if value.hasData, value.playDelta > 0 {
                Capsule()
                  .fill(
                    value.id == values.last?.id
                      ? Color(red: 0.08, green: 0.56, blue: 0.48)
                      : Color(red: 0.08, green: 0.56, blue: 0.48).opacity(0.35)
                  )
                  .frame(
                    height: max(
                      7,
                      CGFloat(value.playDelta) / CGFloat(maximum) * 27
                    )
                  )
              } else if value.hasData {
                Circle()
                  .stroke(
                    value.id == values.last?.id
                      ? Color(red: 0.08, green: 0.56, blue: 0.48)
                      : Color.secondary.opacity(0.55),
                    lineWidth: 1.25
                  )
                  .frame(width: 5, height: 5)
              } else {
                Capsule()
                  .stroke(
                    Color.secondary.opacity(0.3),
                    style: StrokeStyle(lineWidth: 1, dash: [2, 2])
                  )
                  .frame(height: 3)
              }
              Text(value.dayLabel)
                .font(.system(size: 8, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
            .frame(maxWidth: .infinity)
          }
        }
        .frame(height: 41)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trendAccessibilityLabel(values))
      } else {
        Text(localized(.trendUnavailable))
          .font(.caption2)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, minHeight: 41, alignment: .center)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func trendAccessibilityLabel(
    _ values: [SongBriefWidgetDailyPlayDelta]
  ) -> String {
    let entries = values.compactMap { value in
      value.hasData ? "\(value.dayLabel): +\(value.playDelta)" : nil
    }
    return localized(.trendAccessibility, ListFormatter.localizedString(byJoining: entries))
  }

  private var emptyContent: some View {
    VStack(alignment: .leading, spacing: 8) {
      Image(systemName: "music.note.list")
        .font(.title2)
        .foregroundStyle(Color(red: 0.08, green: 0.56, blue: 0.48))
      Text("SongBrief")
        .font(.headline.weight(.bold))
      Text(localized(.openApp))
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  private func metric(_ label: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
      Text(value)
        .font(.caption.weight(.bold))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }


  @ViewBuilder
  private func widgetBackground<Content: View>(
    @ViewBuilder content: () -> Content
  ) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      content()
        .containerBackground(.fill.tertiary, for: .widget)
    } else {
      content()
        .padding()
        .background(Color(.systemBackground))
    }
  }
}

struct SongBriefWidget: Widget {
  let kind = "SongBriefWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SongBriefWidgetProvider()) { entry in
      SongBriefWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("SongBrief")
    .description(localized(.latestDescription))
    .supportedFamilies([.systemSmall, .systemMedium])
  }

}

struct SongBriefWeeklyWidgetEntryView: View {
  let entry: SongBriefWidgetEntry

  var body: some View {
    widgetBackground {
      if let summary = entry.summary {
        weeklyContent(summary)
      } else {
        emptyContent
      }
    }
  }

  private func weeklyContent(
    _ summary: SongBriefWidgetSummary
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label(
          localized(.weeklySummary),
          systemImage: "chart.bar.xaxis"
        )
        .font(.headline.weight(.bold))
        Spacer(minLength: 4)
        Text(summary.latestCapturedAt, style: .date)
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary)
      }

      HStack(alignment: .bottom, spacing: 14) {
        VStack(alignment: .leading, spacing: 1) {
          Text(localized(.recent7Days))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
          if summary.recent7ObservedDays > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
              Text("+\(summary.recent7PlayDelta)")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
              Text(localized(summary.recent7PlayDelta == 1 ? .play : .plays))
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.8)
            }
          } else {
            Text("—")
              .font(.system(size: 32, weight: .black, design: .rounded))
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: 112, alignment: .leading)

        VStack(alignment: .leading, spacing: 2) {
          Text(localized(.previous7Days))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(
            summary.previous7ObservedDays > 0
              ? "+\(summary.previous7PlayDelta)"
              : "—"
          )
          .font(.title3.weight(.bold))
          .foregroundStyle(.primary)
        }
        .frame(maxWidth: 88, alignment: .leading)

        weeklyChart(summary.dailyPlayDeltas)
      }

      HStack(spacing: 12) {
        Label(
          hours(summary.recent7ListeningSecondsDelta),
          systemImage: "headphones"
        )
        Spacer(minLength: 4)
        Label(
          localized(.recorded7Days, String(summary.recent7ObservedDays)),
          systemImage: "calendar.badge.checkmark"
        )
      }
      .font(.caption2.weight(.semibold))
      .foregroundStyle(.secondary)
    }
  }

  private func weeklyChart(
    _ values: [SongBriefWidgetDailyPlayDelta]
  ) -> some View {
    let maximum = max(
      values.filter(\.hasData).map(\.playDelta).max() ?? 0,
      1
    )

    return HStack(alignment: .bottom, spacing: 3) {
      ForEach(values) { value in
        VStack(spacing: 2) {
          Spacer(minLength: 0)
          if value.hasData, value.playDelta > 0 {
            Capsule()
              .fill(
                value.id == values.last?.id
                  ? accent
                  : accent.opacity(0.35)
              )
              .frame(
                height: max(
                  7,
                  CGFloat(value.playDelta) / CGFloat(maximum) * 31
                )
              )
          } else if value.hasData {
            Circle()
              .stroke(
                value.id == values.last?.id
                  ? accent
                  : Color.secondary.opacity(0.55),
                lineWidth: 1.25
              )
              .frame(width: 5, height: 5)
          } else {
            Capsule()
              .stroke(
                Color.secondary.opacity(0.3),
                style: StrokeStyle(lineWidth: 1, dash: [2, 2])
              )
              .frame(height: 3)
          }
          Text(value.dayLabel)
            .font(.system(size: 8, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 47)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(trendAccessibilityLabel(values))
  }

  private var emptyContent: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(
        localized(.weeklySummary),
        systemImage: "chart.bar.xaxis"
      )
      .font(.headline.weight(.bold))
      Text(localized(.openSongBriefRecords))
      .font(.caption)
      .foregroundStyle(.secondary)
    }
  }

  private var accent: Color {
    Color(red: 0.08, green: 0.56, blue: 0.48)
  }

  private func trendAccessibilityLabel(
    _ values: [SongBriefWidgetDailyPlayDelta]
  ) -> String {
    let entries = values.compactMap { value in
      value.hasData ? "\(value.dayLabel): +\(value.playDelta)" : nil
    }
    return localized(.trendAccessibility, ListFormatter.localizedString(byJoining: entries))
  }

  @ViewBuilder
  private func widgetBackground<Content: View>(
    @ViewBuilder content: () -> Content
  ) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      content()
        .containerBackground(.fill.tertiary, for: .widget)
    } else {
      content()
        .padding()
        .background(Color(.systemBackground))
    }
  }
}

struct SongBriefTodayWidgetEntryView: View {
  let entry: SongBriefWidgetEntry

  var body: some View {
    widgetBackground {
      if let summary = entry.summary {
        todayContent(summary)
      } else {
        emptyContent
      }
    }
  }

  private func todayContent(
    _ summary: SongBriefWidgetSummary
  ) -> some View {
    let recordedToday = songBriefGregorianCalendar.isDateInToday(
      summary.latestCapturedAt
    )
    let todayDelta = summary.dailyPlayDeltas.last

    return VStack(alignment: .leading, spacing: 8) {
      Label(localized(.today), systemImage: "calendar")
        .font(.headline.weight(.bold))

      Spacer(minLength: 0)

      if recordedToday, !summary.hasComparableDelta {
        Label(
          localized(.comparisonUnavailable),
          systemImage: "questionmark.circle"
        )
        .font(.title3.weight(.bold))
        .foregroundStyle(.secondary)
        .minimumScaleFactor(0.8)
        Text(localized(.matchingProfileRequired))
        .font(.caption2)
        .foregroundStyle(.secondary)
      } else if recordedToday, let todayDelta, todayDelta.hasData {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("+\(todayDelta.playDelta)")
            .font(.system(size: 34, weight: .black, design: .rounded))
            .foregroundStyle(accent)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Text(localized(todayDelta.playDelta == 1 ? .play : .plays))
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .minimumScaleFactor(0.8)
        }
        Text(localized(.sinceYesterday))
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary)
      } else if recordedToday {
        Label(
          localized(.recordedToday),
          systemImage: "checkmark.circle.fill"
        )
        .font(.title3.weight(.bold))
        .foregroundStyle(accent)
        .minimumScaleFactor(0.8)
        Text(localized(.previousDayRequired))
        .font(.caption2)
        .foregroundStyle(.secondary)
      } else {
        Label(
          localized(.waitingToday),
          systemImage: "clock"
        )
        .font(.title3.weight(.bold))
        .minimumScaleFactor(0.8)
        Text(localized(.lastRecord))
          .font(.caption2)
          .foregroundStyle(.secondary)
      }

      Spacer(minLength: 0)

      HStack {
        Image(systemName: "arrow.clockwise")
        if recordedToday {
          Text(summary.latestCapturedAt, style: .time)
        } else {
          Text(summary.latestCapturedAt, style: .date)
        }
      }
      .font(.caption2.weight(.semibold))
      .foregroundStyle(.secondary)
    }
  }

  private var emptyContent: some View {
    VStack(alignment: .leading, spacing: 8) {
      Image(systemName: "calendar")
        .font(.title2)
        .foregroundStyle(accent)
      Text(localized(.today))
        .font(.headline.weight(.bold))
      Text(localized(.openSongBriefRecord))
      .font(.caption)
      .foregroundStyle(.secondary)
    }
  }

  private var accent: Color {
    Color(red: 0.08, green: 0.56, blue: 0.48)
  }

  @ViewBuilder
  private func widgetBackground<Content: View>(
    @ViewBuilder content: () -> Content
  ) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      content()
        .containerBackground(.fill.tertiary, for: .widget)
    } else {
      content()
        .padding()
        .background(Color(.systemBackground))
    }
  }
}

struct SongBriefWeeklyWidget: Widget {
  let kind = "SongBriefWeeklyWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SongBriefWidgetProvider()) { entry in
      SongBriefWeeklyWidgetEntryView(entry: entry)
    }
    .configurationDisplayName(
      localized(.weeklyTitle)
    )
    .description(localized(.weeklyDescription))
    .supportedFamilies([.systemMedium])
  }

}

struct SongBriefTodayWidget: Widget {
  let kind = "SongBriefTodayWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SongBriefWidgetProvider()) { entry in
      SongBriefTodayWidgetEntryView(entry: entry)
    }
    .configurationDisplayName(
      localized(.todayTitle)
    )
    .description(localized(.todayDescription))
    .supportedFamilies([.systemSmall])
  }

}

@main
struct SongBriefWidgetBundle: WidgetBundle {
  var body: some Widget {
    SongBriefWidget()
    SongBriefWeeklyWidget()
    SongBriefTodayWidget()
  }
}
