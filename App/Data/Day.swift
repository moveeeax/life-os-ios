import Foundation

/// Local days and times as the API takes and gives them: a day is
/// YYYY-MM-DD in the person's zone, a moment is RFC 3339.
enum Day {
    static var zone: String { TimeZone.current.identifier }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "ru_RU")
        return c
    }

    /// YYYY-MM-DD of the local day `offset` days from today.
    static func string(_ offset: Int = 0, from now: Date = .now) -> String {
        let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = .current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: day)
    }

    /// "Пн, 9 нояб." for the local day `offset` days from today.
    static func label(_ offset: Int = 0, from now: Date = .now) -> String {
        let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEEEE, d MMM"
        let s = f.string(from: day)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// A moment of RFC 3339, with or without fractions of a second.
    static func moment(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// The local hour of a moment as a fraction (14:18 is 14.3).
    static func hour(_ d: Date) -> Double {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }

    /// "15:00" in local time.
    static func clock(_ d: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// "18:00" from "18:00" or "08:30" (as tasks give it) to the app's "8:30".
    static func clock(_ hhmm: String) -> String {
        hhmm.hasPrefix("0") && hhmm.count == 5 ? String(hhmm.dropFirst()) : hhmm
    }
}

/// How the app writes money and the weather.
enum Words {
    /// The sign of a currency the app knows, else its code.
    static func currency(_ code: String) -> String {
        switch code {
        case "KZT": "₸"
        case "USD": "$"
        case "EUR": "€"
        case "RUB": "₽"
        case "GBP": "£"
        case "GEL": "₾"
        case "TRY": "₺"
        case "THB": "฿"
        default: code
        }
    }

    /// "−2°, ясно": the temperature with a true minus and the WMO code in
    /// words (the server gives them in English).
    static func weather(_ w: NowWeather) -> String {
        let t = Int(w.temperature.rounded())
        let degrees = (t < 0 ? "\u{2212}\(-t)" : "\(t)") + "°"
        return sky(w.code).map { degrees + ", " + $0 } ?? degrees
    }

    /// WMO 4677 codes as Open-Meteo uses them.
    static func sky(_ code: Int) -> String? {
        switch code {
        case 0: "ясно"
        case 1: "почти ясно"
        case 2: "переменная облачность"
        case 3: "пасмурно"
        case 45, 48: "туман"
        case 51, 53, 55, 56, 57: "морось"
        case 61, 63, 65, 66, 67, 80, 81, 82: "дождь"
        case 71, 73, 75, 77, 85, 86: "снег"
        case 95, 96, 99: "гроза"
        default: nil
        }
    }
}

extension Num {
    /// A count without a needless fraction: 5, 2,5.
    static func trim(_ n: Double) -> String {
        n.rounded() == n ? int(Int(n)) : dec(n)
    }
}
