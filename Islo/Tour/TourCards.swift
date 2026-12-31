import SwiftUI

/// The first and last steps, which fill the island.
struct TourCard: View {
    let step: Tour.Step
    let model: IslandModel

    static let width: CGFloat = 470
    static func height(_ step: Tour.Step) -> CGFloat { step == .welcome ? 194 : 212 }

    var body: some View {
        Group {
            if step == .welcome { WelcomeCard(tour: model.core.tour) } else { SetupCard(settings: model.core.settings, tour: model.core.tour) }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 10)
        .frame(width: Self.width, height: Self.height(step))
        // The camera is in the middle of the top row on a notched screen.
        .padding(.top, model.metrics.style == .notch ? model.metrics.closedSize.height : 8)
    }
}

private struct WelcomeCard: View {
    let tour: Tour

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 68, height: 68).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Hi, I'm Islo")).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    Text(L("Music, timers, to-dos and more, at the top of your Mac. Learn it all in a minute."))
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            languages
            HStack(spacing: 8) {
                TourButton(L("Not now"), isMain: false) { tour.stop() }
                TourButton(L("Show me"), isMain: true) { tour.next() }
            }
        }
    }

    private var languages: some View {
        let localizer = Localizer.shared
        return HStack(spacing: 0) {
            ForEach(Language.allCases, id: \.self) { language in
                let isSelected = localizer.language == language
                // Choosing the Mac's own language means following the Mac, as it does until you choose.
                Button { localizer.choose(language == localizer.systemLanguage ? nil : language) } label: {
                    Text(language.shortName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(isSelected ? 1 : 0.45))
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(.white.opacity(isSelected ? 0.16 : 0), in: .capsule)
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .fixedSize()
    }
}

private extension Language {
    var shortName: String { self == .portuguese ? "Português" : name }
}

private struct SetupCard: View {
    @Bindable var settings: AppSettings
    let tour: Tour
    @State private var opensAtLogin = LoginItem.isOn

    var body: some View {
        VStack(spacing: 10) {
            Text(L("Make it yours")).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).padding(.bottom, 2)
            row(L("Open the island when you")) {
                TourChoice(selection: $settings.openGesture, options: [(.hover, L("Hover")), (.click, L("Click"))])
            }
            row(L("Trackpad haptics")) {
                TourChoice(selection: $settings.haptics, options: [(.off, L("Off")), (.light, L("Light")), (.strong, L("Strong"))])
                    // Lets you feel each choice while your finger is still on the trackpad.
                    .onChange(of: settings.haptics) { _, new in Haptics.play(.open, strength: new) }
            }
            row(L("Open Islo when you log in")) {
                Toggle(L("Open Islo when you log in"), isOn: $opensAtLogin)
                    .labelsHidden().toggleStyle(.switch).tint(Palette.green)
                    .onChange(of: opensAtLogin) { _, on in
                        try? LoginItem.set(on)
                        opensAtLogin = LoginItem.isOn
                    }
            }
            TourButton(L("Done"), isMain: true) { tour.next() }.padding(.top, 4)
        }
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 12)
            control()
        }
        .frame(height: 28)
    }
}

/// A segmented control that belongs on the black island.
private struct TourChoice<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isSelected = selection == option.value
                Button { withAnimation(Motion.morph) { selection = option.value } } label: {
                    Text(option.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(isSelected ? 1 : 0.5))
                        .padding(.horizontal, 12)
                        .frame(minWidth: 58)
                        .frame(height: 22)
                        .background { if isSelected { Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "choice", in: space) } }
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.white.opacity(0.08), in: .capsule)
        .fixedSize()
    }
}

private struct TourButton: View {
    let title: String
    let isMain: Bool
    let action: () -> Void

    init(_ title: String, isMain: Bool, action: @escaping () -> Void) { (self.title, self.isMain, self.action) = (title, isMain, action) }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isMain ? .black : .white.opacity(0.8))
                .padding(.horizontal, 20)
                .frame(minWidth: 104)
                .frame(height: 34)
                .background(isMain ? .white : .white.opacity(0.12), in: .capsule)
        }
        .buttonStyle(IslandButtonStyle())
    }
}
