import Foundation

/// The four distinguishable session states (design §11), computed from the
/// current New York time, the mode's active window, and the session date of
/// the latest response. All shown times are New York times.
public struct SessionStatus: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case live
        case overForToday
        case notStarted
        case error
    }

    public let phase: Phase
    public let colour: StatusColour
    /// The short headline shown next to the status dot.
    public let headline: String
    /// Amber banner shown only when the data is from an earlier session.
    public let banner: String?
}

public enum SessionStatusCalculator {
    private static let newYork = TimeZone(identifier: "America/New_York")!

    /// Current New York time as "07:42".
    private static func newYorkClock(_ now: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = newYork
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: now)
    }

    /// A session stamp as "пятницу, 27 ноября" — the banner reads "за ⟨date⟩",
    /// which in Russian takes the accusative. Foundation's ru locale only
    /// gives the nominative ("пятница"), so the weekday is re-cased here.
    private static func sessionDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = newYork
        formatter.locale = Locale(identifier: "ru_RU")

        formatter.dateFormat = "EEEE"
        let weekday = formatter.string(from: date)
        let accusative = [
            "понедельник": "понедельник",
            "вторник": "вторник",
            "среда": "среду",
            "четверг": "четверг",
            "пятница": "пятницу",
            "суббота": "субботу",
            "воскресенье": "воскресенье",
        ][weekday] ?? weekday

        formatter.dateFormat = "d MMMM"
        return accusative + ", " + formatter.string(from: date)
    }

    public static func status(
        now: Date, mode: Mode, sessionDate: Date?, lastError: String?
    ) -> SessionStatus {
        let isPre = mode.id == .premarket

        if lastError != nil {
            let backoff = RefreshPolicy.seconds(now: now, mode: mode, sessionDate: sessionDate, lastError: lastError)
            return SessionStatus(
                phase: .error,
                colour: .red,
                headline: locf("Connection lost · retry in %d s", backoff),
                banner: staleBanner(mode: mode, sessionDate: sessionDate, now: now)
            )
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYork
        let weekday = calendar.component(.weekday, from: now)
        let isWeekday = weekday >= 2 && weekday <= 6
        let minutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let inWindow = mode.activeWindow.contains(minutes)
        let freshToday = sessionDate.map { SessionDating.isNewYorkDay($0, sameAs: now) } ?? false

        if isWeekday && inWindow && freshToday {
            let template = isPre ? "Premarket · %@ ET" : "Regular session · %@ ET"
            return SessionStatus(
                phase: .live,
                colour: .green,
                headline: locf(template, newYorkClock(now)),
                banner: nil
            )
        }

        if isWeekday && freshToday && !inWindow {
            let headline = isPre ? loc("Premarket over · today's data") : loc("Session closed · today's data")
            return SessionStatus(phase: .overForToday, colour: .grey, headline: headline, banner: nil)
        }

        return SessionStatus(
            phase: .notStarted,
            colour: .grey,
            headline: loc("Market closed"),
            banner: staleBanner(mode: mode, sessionDate: sessionDate, now: now)
        )
    }

    /// "Показан премаркет за ⟨date⟩" for premarket data, "Показана сессия за
    /// ⟨date⟩" for regular-session data; nil when there is no session date to show.
    private static func staleBanner(mode: Mode, sessionDate: Date?, now: Date) -> String? {
        guard let sessionDate else { return nil }
        let template = mode.id == .premarket ? "Showing premarket for %@" : "Showing session for %@"
        return locf(template, sessionDay(sessionDate))
    }
}
