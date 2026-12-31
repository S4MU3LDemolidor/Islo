import SwiftUI
import Observation

nonisolated struct PriceAlert: Codable, Hashable, Sendable {
    var target: Double
    /// True when waiting for the price to rise to the target, false when waiting for it to fall.
    var isAbove: Bool

    func isReached(at price: Double) -> Bool { isAbove ? price >= target : price <= target }

    /// A round amount near half a percent of the price: 2 for a $390 stock, 500 for a $90,000 coin.
    static func step(for price: Double) -> Double {
        guard price > 0 else { return 1 }
        let raw = price * 0.005
        let scale = pow(10, floor(log10(raw)))
        let lead = raw / scale
        return (lead < 1.5 ? 1 : lead < 3.5 ? 2 : lead < 7.5 ? 5 : 10) * scale
    }

    /// The first round amount at least 2% above the price.
    static func suggestion(for price: Double) -> Double {
        let step = step(for: price)
        return (price * 1.02 / step).rounded(.up) * step
    }
}

nonisolated struct PriceHit: Hashable, Sendable {
    var holding: Holding
    var alert: PriceAlert
    var currency: String
}

@Observable
final class MarketStore {
    private(set) var holdings: [Holding] { didSet { save() } }
    private(set) var quotes: [String: Quote] = [:]
    private(set) var logos: [String: NSImage] = [:]
    private(set) var failed: Set<String> = []
    var selectedID: String { didSet { defaults.set(selectedID, forKey: "markets.selected") } }
    /// The one price that stays in the closed island, if any.
    private(set) var pinnedID: String? { didSet { defaults.set(pinnedID, forKey: "markets.pinned") } }

    /// One alert per symbol. It goes away once it has gone off.
    private(set) var alerts: [String: PriceAlert] {
        didSet { defaults.set(try? JSONEncoder().encode(alerts), forKey: "markets.alerts") }
    }
    @ObservationIgnored var onPriceHit: ((PriceHit) -> Void)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private(set) var isCardVisible = false
    @ObservationIgnored private var loading: Set<String> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: "markets.holdings").flatMap { try? JSONDecoder().decode([Holding].self, from: $0) }
        let list = saved ?? Holding.starters
        holdings = list
        alerts = defaults.data(forKey: "markets.alerts").flatMap { try? JSONDecoder().decode([String: PriceAlert].self, from: $0) } ?? [:]
        let ids = list.map(\.id)
        selectedID = defaults.string(forKey: "markets.selected").flatMap { ids.contains($0) ? $0 : nil } ?? ids.first ?? ""
        pinnedID = defaults.string(forKey: "markets.pinned").flatMap { ids.contains($0) ? $0 : nil }
    }

    var selected: Holding? { holdings.first { $0.id == selectedID } ?? holdings.first }
    var pinned: Holding? { holdings.first { $0.id == pinnedID } }

    func start() {
        Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshNeeded(olderThan: 50)
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(5))
            }
        }
    }

    func cardAppeared() {
        isCardVisible = true
        Task { await refreshNeeded(olderThan: 30) }
    }

    func cardDisappeared() { isCardVisible = false }

    /// Only asks for prices that matter: everything while the card is open, otherwise the pinned one and those with an alert.
    private func refreshNeeded(olderThan age: TimeInterval) async {
        let wanted = holdings.filter { isCardVisible || $0.id == pinnedID || alerts[$0.id] != nil }
        await withTaskGroup(of: Void.self) { group in
            for holding in wanted where quotes[holding.id].map({ -$0.fetchedAt.timeIntervalSinceNow > age }) ?? true {
                group.addTask { await self.load(holding) }
            }
        }
    }

    private func load(_ holding: Holding) async {
        guard loading.insert(holding.id).inserted else { return }
        defer { loading.remove(holding.id) }
        do {
            let quote = try await MarketAPI.quote(for: holding)
            quotes[holding.id] = quote
            failed.remove(holding.id)
            checkAlert(holding, quote)
        } catch {
            failed.insert(holding.id)
        }
        if logos[holding.id] == nil, let url = MarketAPI.logoURL(for: holding),
           let data = try? await MarketAPI.get(url), let image = NSImage(data: data) {
            logos[holding.id] = image
        }
    }

    // MARK: Alerts

    func setAlert(_ holding: Holding, at target: Double) {
        guard target > 0, let price = quotes[holding.id]?.price, target != price else { return }
        alerts[holding.id] = PriceAlert(target: target, isAbove: target > price)
    }

    func removeAlert(_ holding: Holding) { alerts[holding.id] = nil }

    func checkAlert(_ holding: Holding, _ quote: Quote) {
        guard let alert = alerts[holding.id], alert.isReached(at: quote.price) else { return }
        alerts[holding.id] = nil
        selectedID = holding.id
        onPriceHit?(PriceHit(holding: holding, alert: alert, currency: quote.currency))
    }

    #if DEBUG
    func simulate(_ quote: Quote, for holding: Holding) {
        quotes[holding.id] = quote
        checkAlert(holding, quote)
    }
    #endif

    // MARK: Editing

    /// Adds a symbol only if it has a price. Returns a message to show when it can't.
    func add(_ text: String, kind: Holding.Kind) async -> String? {
        let ticker = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard !ticker.isEmpty else { return nil }
        let holding = Holding(ticker: ticker, kind: kind)
        guard !holdings.contains(holding) else { return L("\(ticker) is already in your list.") }
        do {
            quotes[holding.id] = try await MarketAPI.quote(for: holding)
            holdings.append(holding)
            await load(holding)
            return nil
        } catch MarketAPI.Failure.notFound {
            return kind == .stock ? L("No stock called \(ticker). Brazilian stocks end in .SA, like PETR4.SA.") : L("Coinbase has no price for \(ticker).")
        } catch {
            return L("Couldn't check \(ticker). Try again in a moment.")
        }
    }

    func remove(_ holding: Holding) {
        holdings.removeAll { $0 == holding }
        if pinnedID == holding.id { pinnedID = nil }
        alerts[holding.id] = nil
        if selectedID == holding.id { selectedID = holdings.first?.id ?? "" }
    }

    func move(from source: IndexSet, to destination: Int) {
        holdings.move(fromOffsets: source, toOffset: destination)
    }

    func togglePin(_ holding: Holding) {
        pinnedID = pinnedID == holding.id ? nil : holding.id
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(holdings), forKey: "markets.holdings")
    }
}
