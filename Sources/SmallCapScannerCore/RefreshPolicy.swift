import Foundation

/// The refresh cadence (design §10): fast only when the mode's session is in
/// progress and the latest response belongs to today's session; 60 seconds
/// every other case; 30 seconds after a failed request. No holiday calendar:
/// on a holiday the data never becomes fresh, so polling stays slow.
public enum RefreshPolicy {
    public static func seconds(
        now: Date, mode: Mode, sessionDate: Date?, lastError: String?
    ) -> Int {
        if lastError != nil { return 30 }
        var calendar = Calendar(identifier: .gregorian)
        let newYork = TimeZone(identifier: "America/New_York")!
        calendar.timeZone = newYork

        let weekday = calendar.component(.weekday, from: now)
        let isWeekday = weekday >= 2 && weekday <= 6 // Monday..Friday

        let minutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let inWindow = mode.activeWindow.contains(minutes)

        let freshToday = sessionDate.map { SessionDating.isNewYorkDay($0, sameAs: now) } ?? false

        if isWeekday && inWindow && freshToday {
            return mode.fastInterval
        }
        return 60
    }
}
