import SwiftUI

struct WeatherCard: View {
    let model: IslandModel

    static func height(hasForecast: Bool) -> CGFloat { hasForecast ? 172 : 132 }

    private var weather: WeatherStore { model.core.weather }

    var body: some View {
        Group {
            if weather.place == nil {
                message(symbol: "cloud.sun.fill", L("The weather, and a warning before it rains."), button: L("Choose your city"))
            } else if let forecast = weather.forecast {
                details(forecast)
            } else if weather.hasFailed {
                message(symbol: "wifi.slash", L("The weather isn't available right now. Islo keeps trying."))
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(Motion.morph, value: weather.forecast)
        .onAppear { weather.cardAppeared() }
    }

    private func message(symbol: String, _ text: String, button: String? = nil) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 26, weight: .medium))
            Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            if let button {
                PillButton(button, tint: Palette.accent) {
                    model.close()
                    model.core.showSettings(.weather)
                }
            }
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 10)
    }

    private func details(_ forecast: Forecast) -> some View {
        let degrees = model.core.settings.degrees
        return VStack(spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: forecast.sky.symbol(isDay: forecast.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 36, weight: .medium))
                    .frame(width: 50, height: 46)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                Text(degrees.text(forecast.celsius))
                    .font(.system(size: 44, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .fixedSize()
                VStack(alignment: .leading, spacing: 1) {
                    Text(weather.place?.name ?? "").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    Text(L("\(forecast.sky.title), feels like \(degrees.text(forecast.feelsLike))")).foregroundStyle(Palette.secondary)
                    Text(Self.rain(forecast)).foregroundStyle(forecast.minutesUntilRain() == nil ? Palette.secondary : Palette.blue)
                }
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Label(degrees.text(forecast.high), systemImage: "arrow.up").labelStyle(.tight)
                    Label(degrees.text(forecast.low), systemImage: "arrow.down").labelStyle(.tight).foregroundStyle(Palette.secondary)
                }
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .fixedSize()
            }
            .padding(.horizontal, 6)
            HStack(spacing: 0) {
                // The first one is the hour we're in.
                ForEach(Array(forecast.hours.prefix(8).enumerated()), id: \.element.time) { index, hour in
                    VStack(spacing: 5) {
                        Text(index == 0 ? L("Now") : Self.hour(hour.time, in: forecast.timeZone)).foregroundStyle(Palette.secondary)
                        Image(systemName: hour.sky.symbol(isDay: hour.isDay)).symbolRenderingMode(.multicolor).font(.system(size: 14)).frame(height: 17)
                        Text(degrees.text(hour.celsius)).foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(hour.sky.title)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .frame(height: 78)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 16, style: .continuous))
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .transition(.blurReplace)
    }

    static func rain(_ forecast: Forecast) -> String {
        if let minutes = forecast.minutesUntilRain() { return L("Rain in about \(minutes) min") }
        let chance = forecast.topRainChance
        return chance < 30 ? L("No rain in the next hours") : L("\(chance)% chance of rain in the next hours")
    }

    /// 3 PM or 15, in the city's own time.
    private static func hour(_ date: Date, in zone: TimeZone) -> String {
        var style = Date.FormatStyle(locale: Localizer.shared.locale, timeZone: zone)
        style = style.hour(.defaultDigits(amPM: .abbreviated))
        return date.formatted(style)
    }
}
