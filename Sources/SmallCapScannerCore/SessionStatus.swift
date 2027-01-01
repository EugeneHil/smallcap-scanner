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
        /// No answer yet for the current mode: launch, or a mode switch.
        case loading
    }

    public let phase: Phase
    public let colour: StatusColour
    /// The short headline shown next to the status dot.
    public let headline: String
    /// Amber banner shown only when the data is from an earlier session.
    public let banner: String?

    /// The neutral state before the first answer of the current mode.
    public static let loading = SessionStatus(
        phase: .loading, colour: .grey, headline: loc("Loading…"), banner: nil
    )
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
        now: Date, mode: Mode, sessionDate: Date?, lastError: ScanError?
    ) -> SessionStatus {
        if let lastError {
            let backoff = RefreshPolicy.seconds(
                now: now, mode: mode, sessionDate: sessionDate, failed: true
            )
            return SessionStatus(
                phase: .error,
                colour: .red,
                headline: locf(errorHeadlineKey(lastError.kind), backoff),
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
            return SessionStatus(
                phase: .live,
                colour: .green,
                headline: locf(mode.liveHeadlineKey, newYorkClock(now)),
                banner: nil
            )
        }

        if isWeekday && freshToday && !inWindow {
            return SessionStatus(
                phase: .overForToday, colour: .grey, headline: loc(mode.overHeadlineKey), banner: nil
            )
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
        return locf(mode.staleBannerKey, sessionDay(sessionDate))
    }

    private static func errorHeadlineKey(_ kind: ScanError.Kind) -> String {
        switch kind {
        case .cookieRejected: return "Cookie rejected · retry in %d s"
        case .throttled: return "Too many requests · retry in %d s"
        case .connection: return "Connection lost · retry in %d s"
        }
    }
}
