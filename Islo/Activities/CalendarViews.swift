import SwiftUI

extension CalendarEvent {
    var tint: Color { Color(red: red, green: green, blue: blue) }

    var timeText: String {
        isAllDay ? L("All day") : "\(Format.time(start)) – \(Format.time(end))"
    }
}

struct CalendarCard: View {
    let calendar: CalendarMonitor
    let onJoin: (CalendarEvent) -> Void
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var month = Calendar.current.startOfDay(for: .now)
    @State private var movesForward = true

    var body: some View {
        Group {
            switch calendar.access {
            case .granted:
                HStack(alignment: .top, spacing: 18) {
                    monthGrid.frame(width: 172)
                    agenda.frame(maxWidth: .infinity)
                }
                .padding(.leading, 22)
                .padding(.trailing, 18)
                .padding(.top, 6)
            case .undecided:
                invitation(L("See your day here, and get a reminder before each meeting."), button: L("Connect calendar")) { calendar.connect() }
            case .denied:
                invitation(L("Islo can't see your calendar yet."), button: L("Allow in System Settings")) { SystemSettings.open(.calendars) }
            }
        }
        .onAppear { calendar.load(month: month) }
    }

    private func invitation(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar").font(.system(size: 28, weight: .light)).foregroundStyle(Palette.secondary)
            Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
            PillButton(button, tint: .white, action: action)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 60)
        .padding(.top, 26)
    }

    // MARK: Month

    private var monthGrid: some View {
        VStack(spacing: 3) {
            HStack(spacing: 0) {
                Text(Format.date(month, .dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.interpolate)
                    .padding(.leading, 5)
                Spacer(minLength: 4)
                arrow("chevron.left", L("Previous month"), by: -1)
                arrow("chevron.right", L("Next month"), by: 1)
            }
            .frame(height: 22)
            weekdays
            days
                .id(month)
                .transition(.page(forward: movesForward, reduceMotion: false))
        }
    }

    private func arrow(_ symbol: String, _ label: String, by months: Int) -> some View {
        Button {
            guard let new = Calendar.current.date(byAdding: .month, value: months, to: month) else { return }
            calendar.load(month: new)
            movesForward = months > 0
            withAnimation(Motion.morph) { month = new }
        } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.6)).frame(width: 22, height: 20)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(label)
        .help(label)
    }

    private var weekdays: some View {
        // The letters follow Islo's language. The day a week starts on stays as the Mac has it.
        let firstDay = Calendar.current.firstWeekday
        var system = Calendar.current
        system.locale = Localizer.shared.locale
        let letters = system.veryShortStandaloneWeekdaySymbols
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                Text(letters[(index + firstDay - 1) % 7])
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    private var days: some View {
        MonthDays(month: month, selected: day, events: calendar.days) { date in
            withAnimation(Motion.press) { day = date }
        }
    }

    // MARK: Events

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(Calendar.current.isDateInToday(day) ? L("Today") : Format.date(day, .dateTime.weekday(.wide).day().month(.abbreviated)))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.interpolate)
                Spacer()
                Button { NSWorkspace.shared.open(URL(filePath: "/System/Applications/Calendar.app")) } label: {
                    Image(systemName: "arrow.up.forward.app").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityLabel(L("Open Calendar"))
                .help(L("Open Calendar to add or change events"))
            }
            .frame(height: 22)

            let events = calendar.days[day] ?? []
            if events.isEmpty {
                Text(L("Nothing planned"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    ScrollView {
                        VStack(spacing: 5) {
                            ForEach(events) { row($0, now: context.date) }
                        }
                        .padding(.bottom, 14)
                    }
                    .scrollIndicators(.never)
                }
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .id(day)
                .transition(.opacity)
            }
        }
        .frame(height: 176)
    }

    private func row(_ event: CalendarEvent, now: Date) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(event.tint).frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(event.timeText).font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 4)
            if event.link != nil && event.end > now {
                Button { onJoin(event) } label: {
                    Text(L("Join"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(event.start.timeIntervalSince(now) < 600 ? .black : .white)
                        .padding(.horizontal, 11)
                        .frame(height: 24)
                        .background(event.start.timeIntervalSince(now) < 600 ? Palette.green : .white.opacity(0.16), in: .capsule)
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityLabel(L("Join \(event.title)"))
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .frame(height: 40)
        .background(event.tint.opacity(0.16), in: .rect(cornerRadius: 9, style: .continuous))
        .opacity(event.end <= now ? 0.5 : 1)
    }
}

/// The days of a month, drawn in one go. Forty-two separate buttons made the card stutter as it opened.
private struct MonthDays: View {
    let month: Date
    let selected: Date
    let events: [Date: [CalendarEvent]]
    let onSelect: (Date) -> Void

    private static let rowHeight: CGFloat = 22
    @State private var hovered: Int?

    var body: some View {
        let system = Calendar.current
        let grid = CalendarMonitor.grid(for: month)
        Canvas { context, size in
            let width = size.width / 7
            for (index, date) in grid.enumerated() {
                let center = CGPoint(x: (CGFloat(index % 7) + 0.5) * width, y: (CGFloat(index / 7) + 0.5) * Self.rowHeight)
                let isSelected = date == selected
                let isToday = system.isDateInToday(date)
                let isThisMonth = system.isDate(date, equalTo: month, toGranularity: .month)
                if isSelected || hovered == index {
                    let circle = Path(ellipseIn: CGRect(x: center.x - 10.5, y: center.y - 10.5, width: 21, height: 21))
                    context.fill(circle, with: .color(isSelected ? (isToday ? Palette.red : .white) : .white.opacity(0.12)))
                }
                let color = isSelected ? .black : isToday ? Palette.red : Color.white.opacity(isThisMonth ? 0.9 : 0.25)
                context.draw(Text("\(system.component(.day, from: date))")
                    .font(.system(size: 11, weight: isToday || isSelected ? .bold : .medium)).monospacedDigit().foregroundStyle(color), at: center)
                if let first = events[date]?.first, !isSelected {
                    let dot = Path(ellipseIn: CGRect(x: center.x - 1.5, y: center.y + 7.5, width: 3, height: 3))
                    context.fill(dot, with: .color(first.tint.opacity(isThisMonth ? 1 : 0.4)))
                }
            }
        }
        .frame(height: Self.rowHeight * 6)
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { box in
                Color.clear.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let point) = phase { hovered = index(at: point, width: box.size.width) } else { hovered = nil }
                    }
                    .onTapGesture { point in
                        let index = index(at: point, width: box.size.width)
                        if grid.indices.contains(index) { onSelect(grid[index]) }
                    }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L("Day"))
        .accessibilityValue(L("\(Format.date(selected, .dateTime.weekday(.wide).day().month(.wide))), \(events[selected]?.count ?? 0) events"))
        .accessibilityAdjustableAction { direction in
            if let next = system.date(byAdding: .day, value: direction == .increment ? 1 : -1, to: selected) { onSelect(next) }
        }
    }

    private func index(at point: CGPoint, width: CGFloat) -> Int {
        let column = min(max(Int(point.x / (width / 7)), 0), 6)
        return min(max(Int(point.y / Self.rowHeight), 0), 5) * 7 + column
    }
}

// MARK: Closed island

struct MeetingCountdown: View {
    let calendar: CalendarMonitor

    var body: some View {
        Text(calendar.minutesUntilSoon > 0 ? L("\(calendar.minutesUntilSoon) min") : L("Now"))
            .font(.system(size: 12.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Palette.green)
            .contentTransition(.numericText(value: Double(calendar.minutesUntilSoon)))
            .animation(Motion.digits, value: calendar.minutesUntilSoon)
    }
}

struct MeetingIcon: View {
    let calendar: CalendarMonitor
    let size: CGFloat

    var body: some View {
        Image(systemName: calendar.soon?.link == nil ? "calendar" : "video.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Palette.green)
    }
}
