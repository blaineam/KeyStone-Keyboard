// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Typing accuracy as a game: a live streak of keystrokes without a correction, daily accuracy, and a streak of days.
/// Only counts are kept. Nothing you type is stored.
public struct TypingScore: Codable, Equatable, Sendable {
    public var day = ""                 // yyyy-MM-dd of the counters below
    public var typedToday = 0, errorsToday = 0
    public var typedAll = 0, errorsAll = 0
    public var streak = 0, bestStreak = 0
    public var dayStreak = 0, bestDayStreak = 0
    public var lastQualifiedDay = ""
    /// Recently typed characters a backspace may count against (older text is not a mistake).
    public var fresh = 0
    /// Milestones already celebrated today, so each shows once a day.
    public var celebrated: [Int] = []

    public static let qualifyingKeystrokes = 50
    public static let qualifyingAccuracy = 0.9
    public static let milestones = [25, 50, 100, 250, 500, 1000]

    public init() {}

    public static func dayString(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private mutating func roll(_ now: Date) {
        let today = Self.dayString(now)
        if day != today { day = today; typedToday = 0; errorsToday = 0; celebrated = [] }
    }

    /// Returns a milestone streak length when this keystroke reaches one.
    @discardableResult
    public mutating func typed(now: Date = Date()) -> Int? {
        roll(now)
        typedToday += 1; typedAll += 1; streak += 1; fresh = min(fresh + 1, 40)
        bestStreak = max(bestStreak, streak)
        if typedToday >= Self.qualifyingKeystrokes, accuracyToday >= Self.qualifyingAccuracy, lastQualifiedDay != day {
            let yesterday = Self.dayString(Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)
            dayStreak = lastQualifiedDay == yesterday ? dayStreak + 1 : 1
            bestDayStreak = max(bestDayStreak, dayStreak); lastQualifiedDay = day
        }
        guard Self.milestones.contains(streak), !celebrated.contains(streak) else { return nil }
        celebrated.append(streak)
        return streak
    }

    /// A backspace over something just typed is a mistake. Older text is not.
    public mutating func deleted(now: Date = Date()) {
        roll(now)
        guard fresh > 0 else { return }
        fresh -= 1; errorsToday += 1; errorsAll += 1; streak = 0
    }

    public mutating func reset() { self = TypingScore() }
    public mutating func clearFresh() { fresh = 0 }

    public var accuracyToday: Double { typedToday == 0 ? 1 : max(0, 1 - Double(errorsToday) / Double(typedToday)) }
    public var accuracyAll: Double { typedAll == 0 ? 1 : max(0, 1 - Double(errorsAll) / Double(typedAll)) }

    /// The day streak as it stands now: it lapses if neither today nor yesterday qualified.
    public func currentDayStreak(now: Date = Date()) -> Int {
        let today = Self.dayString(now)
        let yesterday = Self.dayString(Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)
        return lastQualifiedDay == today || lastQualifiedDay == yesterday ? dayStreak : 0
    }
}

public extension SharedFlags {
    private static let scoreKey = "typingScore"
    static func saveScore(_ s: TypingScore) { if let d = try? JSONEncoder().encode(s) { setDataAsync(scoreKey, d) } }
    static func loadScore() -> TypingScore? { getData(scoreKey).flatMap { try? JSONDecoder().decode(TypingScore.self, from: $0) } }
}
