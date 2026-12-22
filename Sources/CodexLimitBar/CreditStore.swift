import AppKit
import Foundation

@MainActor
final class CreditStore: NSObject, ObservableObject {
    @Published private(set) var connected: Set<CreditService>
    @Published private(set) var states: [CreditService: CreditAccountState] = [:]
    @Published private(set) var connecting: Set<CreditService> = []
    let keyWindow = KeyConnectionWindow()
    private let credentials: any CreditCredentialStoring
    private let provider: any CreditBalanceProviding
    private let browsers: [CreditService: any BrowserBalanceProviding]
    private let defaults: UserDefaults
    private let interval: Duration
    private var schedule: Task<Void, Never>?
    private var requests: [CreditService: Task<CreditBalance, Error>] = [:]
    private var generations: [CreditService: UUID] = [:]
    private static let settingsKey = "credits.connected-services"

    var visibleServices: [CreditService] {
        CreditService.allCases.filter { connected.contains($0) }.sorted { left, right in
            let lhs = states[left]?.balance
            let rhs = states[right]?.balance
            if (lhs?.unlimited == true) != (rhs?.unlimited == true) { return lhs?.unlimited == true }
            if lhs?.remaining != rhs?.remaining {
                guard let a = lhs?.remaining else { return false }
                guard let b = rhs?.remaining else { return true }
                return a > b
            }
            return CreditService.allCases.firstIndex(of: left)! < CreditService.allCases.firstIndex(of: right)!
        }
    }
    var isRefreshing: Bool { visibleServices.contains { states[$0]?.isRefreshing == true } }

    init(credentials: any CreditCredentialStoring = CreditCredentialStore(),
         provider: any CreditBalanceProviding = CreditAPIClient(),
         qwen: any BrowserBalanceProviding = QwenCloudSession(),
         billing: any BrowserBalanceProviding = OpenAIBillingSession(),
         defaults: UserDefaults = .standard, interval: Duration = .seconds(180)) {
        self.credentials = credentials
        self.provider = provider
        browsers = [.qwenCloud: qwen, .openAIBilling: billing]
        self.defaults = defaults
        self.interval = interval
        let saved = defaults.stringArray(forKey: Self.settingsKey) ?? []
        let active = saved.filter { $0 != "tripoStudio" }
        if active != saved { defaults.set(active, forKey: Self.settingsKey) }
        connected = Set(active.compactMap(CreditService.init(rawValue:)))
        super.init()
        for (service, session) in browsers {
            session.onBalance = { [weak self] balance in
                guard let self, self.connecting.remove(service) != nil else { return }
                self.connected.insert(service)
                self.states[service] = CreditAccountState(balance: balance)
                self.persist()
            }
            session.onCancel = { [weak self] in self?.endSignIn(service) }
            session.onFailure = { [weak self] failure in self?.endSignIn(service, failure: failure) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
    }

    func start() {
        guard schedule == nil else { return }
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await refreshAll()
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
    }

    func stop() {
        schedule?.cancel()
        schedule = nil
        requests.values.forEach { $0.cancel() }
    }

    func signIn(_ service: CreditService) {
        guard let session = browsers[service], !connecting.contains(service) else { return }
        cancelConnection(service)
        connecting.insert(service)
        states[service]?.failure = nil
        session.openSignIn()
    }

    private func endSignIn(_ service: CreditService, failure: CreditFailure? = nil) {
        guard connecting.contains(service) else { return }
        if let failure { states[service, default: CreditAccountState()].failure = failure }
        if connected.contains(service) || failure != nil {
            connecting.remove(service)
        } else {
            Task {
                await browsers[service]?.disconnect()
                connecting.remove(service)
            }
        }
    }

    @discardableResult
    func connect(_ service: CreditService, key: String) async -> Bool {
        guard !service.usesBrowser, !connecting.contains(service) else { return false }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains("\n"), !key.contains("\r") else {
            states[service, default: CreditAccountState()].failure = .authentication
            return false
        }
        requests[service]?.cancel()
        let generation = UUID()
        generations[service] = generation
        connecting.insert(service)
        states[service, default: CreditAccountState()].failure = nil
        let task = Task { try await provider.fetch(service: service, apiKey: key) }
        requests[service] = task
        do {
            let balance = try await task.value
            guard generations[service] == generation else { return false }
            try credentials.save(key, for: service)
            connected.insert(service)
            states[service] = CreditAccountState(balance: balance)
            persist()
            connecting.remove(service)
            requests[service] = nil
            return true
        } catch {
            guard generations[service] == generation else { return false }
            connecting.remove(service)
            requests[service] = nil
            states[service, default: CreditAccountState()].failure = (error as? CreditFailure) ?? .network
            return false
        }
    }

    func cancelConnection(_ service: CreditService) {
        generations[service] = UUID()
        requests[service]?.cancel()
        requests[service] = nil
        connecting.remove(service)
        states[service, default: CreditAccountState()].isRefreshing = false
    }

    func disconnect(_ service: CreditService) async {
        do {
            if !service.usesBrowser { try credentials.delete(service) }
            cancelConnection(service)
            connected.remove(service)
            states[service] = nil
            persist()
            await browsers[service]?.disconnect()
        } catch {
            states[service, default: CreditAccountState()].failure = .keychain
        }
    }

    func refreshAll() async {
        let work = visibleServices.map { service in Task { await self.refresh(service) } }
        for task in work { await task.value }
    }

    func refresh(_ service: CreditService) async {
        guard connected.contains(service), requests[service] == nil, !connecting.contains(service) else { return }
        let generation = UUID()
        generations[service] = generation
        states[service, default: CreditAccountState()].isRefreshing = true
        let task = Task {
            if let session = browsers[service] { return try await session.fetchBalance() }
            guard let key = try credentials.load(service) else { throw CreditFailure.authentication }
            return try await provider.fetch(service: service, apiKey: key)
        }
        requests[service] = task
        do {
            let balance = try await task.value
            guard generations[service] == generation, connected.contains(service) else { return }
            states[service] = CreditAccountState(balance: balance)
        } catch {
            guard generations[service] == generation, connected.contains(service) else { return }
            states[service, default: CreditAccountState()].isRefreshing = false
            states[service, default: CreditAccountState()].failure = (error as? CreditFailure) ?? .network
        }
        requests[service] = nil
    }

    private func persist() { defaults.set(visibleServices.map(\.rawValue), forKey: Self.settingsKey) }
    @objc private func woke() { Task { await refreshAll() } }
}
