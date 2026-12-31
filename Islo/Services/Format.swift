import Foundation

nonisolated enum Format {
    /// 5:00, 13:12, 1:02:33
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 3:30 PM or 15:30, whichever the Mac uses.
    static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localizer.shared.locale))
    }

    /// A date in Islo's language, with a capital letter because it's used on its own.
    static func date(_ date: Date, _ style: Date.FormatStyle) -> String {
        let text = date.formatted(style.locale(Localizer.shared.locale))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// ~15m, ~2h 10m
    static func shortDuration(minutes: Int) -> String {
        guard minutes >= 60 else { return L("~\(minutes)m") }
        let rest = minutes % 60
        return rest == 0 ? L("~\(minutes / 60)h") : L("~\(minutes / 60)h \(rest)m")
    }

    static func price(_ value: Double, currency: String, locale: Locale = Localizer.shared.locale) -> String {
        let digits = abs(value) >= 1 || value == 0 ? 2 : 5
        return value.formatted(
            .currency(code: currency).presentation(.narrow).locale(locale)
                .precision(.fractionLength(digits)))
    }

    static func percent(_ value: Double, locale: Locale = Localizer.shared.locale) -> String {
        abs(value).formatted(.number.precision(.fractionLength(2)).locale(locale)) + "%"
    }

    /// 12.5 GB of memory, where 1 GB is 1,024 MB as Apple counts it.
    static func memory(_ bytes: UInt64, locale: Locale = Localizer.shared.locale) -> String {
        let gigabytes = Double(bytes) / 1_073_741_824
        if gigabytes < 1 { return L("\(String(Int((gigabytes * 1024).rounded()))) MB") }
        return L("\(number(gigabytes, locale)) GB")
    }

    /// 171 GB of storage, where 1 GB is a billion bytes as Finder counts it.
    static func storage(_ bytes: Int64, locale: Locale = Localizer.shared.locale) -> String {
        let gigabytes = Double(bytes) / 1_000_000_000
        return gigabytes >= 1000 ? L("\(number(gigabytes / 1000, locale)) TB") : L("\(String(Int(gigabytes.rounded()))) GB")
    }

    /// 820 KB/s, 4.2 MB/s
    static func speed(_ bytesPerSecond: Double, locale: Locale = Localizer.shared.locale) -> String {
        if bytesPerSecond >= 1_000_000 { return L("\(number(bytesPerSecond / 1_000_000, locale)) MB/s") }
        return L("\(String(Int((bytesPerSecond / 1000).rounded()))) KB/s")
    }

    private static func number(_ value: Double, _ locale: Locale) -> String {
        value.formatted(.number.precision(.fractionLength(value.rounded() == value || value >= 100 ? 0 : 1)).locale(locale))
    }

    /// 45m, 3h, 2 days
    static func uptime(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int(seconds / 60))
        if minutes < 60 { return L("\(minutes)m") }
        if minutes < 2880 { return L("\(minutes / 60)h") }
        return L("\(minutes / 1440) days")
    }

    static func updated(_ date: Date, now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return L("just now") }
        if minutes < 60 { return L("\(minutes)m ago") }
        if minutes < 1440 { return L("\(minutes / 60)h ago") }
        return L("\(minutes / 1440)d ago")
    }
}
