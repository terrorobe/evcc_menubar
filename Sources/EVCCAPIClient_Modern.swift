import Foundation
import Cocoa
import Combine
import os

class EVCCAPIClient: ObservableObject {
    @Published var evccState: EVCCState?
    @Published var isLoading = false
    @Published var error: Error?
    @Published var hasDiscoveredEndpoint = false
    
    private var preferences = UserPreferences.shared
    private var discovery = EVCCDiscovery()
    private var autoDiscoveredEndpoint: String?
    private var isSystemSleeping = false
    
    private var pollingTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        debugLog("EVCCAPIClient init")
        setupSleepWakeHandlers()
        startPolling()
    }
    
    func startPolling() {
        debugLog("startPolling called")
        
        // Cancel any existing polling task
        pollingTask?.cancel()
        
        preferences = UserPreferences.load()
        debugLog("Loaded preferences - updateInterval: \(preferences.updateInterval)s")
        
        // Create a new polling task using Swift concurrency
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.fetchData()
                
                // Use Task.sleep for more precise timing
                do {
                    try await Task.sleep(nanoseconds: UInt64(preferences.updateInterval * 1_000_000_000))
                } catch {
                    // Task was cancelled
                    break
                }
            }
        }
    }
    
    func stopPolling() {
        debugLog("stopPolling called")
        pollingTask?.cancel()
        pollingTask = nil
        debugLog("Polling stopped")
    }
    
    @MainActor
    private func fetchData() async {
        // Skip fetching if system is sleeping
        guard !isSystemSleeping else {
            debugLog("fetchData skipped - system is sleeping")
            return
        }
        
        debugLog("fetchData called")
        
        let endpoint = getEffectiveEndpoint()
        debugLog("Effective endpoint: \(endpoint.isEmpty ? "[empty]" : endpoint)")
        
        guard !endpoint.isEmpty, let url = URL(string: endpoint) else {
            // No endpoint available, try auto-discovery
            if autoDiscoveredEndpoint == nil {
                debugLog("No endpoint configured, starting auto-discovery")
                isLoading = true
                error = nil
                startAutoDiscovery()
            } else {
                debugLog("No valid endpoint and auto-discovery already attempted")
            }
            return
        }
        
        isLoading = true
        error = nil
        
        // Trigger updateDisplay to switch from discovery to connecting animation
        NotificationCenter.default.post(name: Notification.Name("APIStateChanged"), object: nil)
        
        do {
            // Configure request with timeout
            var request = URLRequest(url: url)
            request.timeoutInterval = 15.0
            
            debugLog("Network request started")
            let (data, _) = try await URLSession.shared.data(for: request)
            
            debugLog("Received data: \(data.count) bytes")
            
            let state = try JSONDecoder().decode(EVCCState.self, from: data)
            self.evccState = state
            self.error = nil
            debugLog("Successfully decoded EVCC state")
            
        } catch {
            if error is CancellationError {
                debugLog("Network request was cancelled")
            } else {
                debugLog("Network error: \(error.localizedDescription)", level: .error)
                self.error = error
            }
        }
        
        isLoading = false
    }
    
    // Alternative implementation using Combine
    private func setupPollingWithCombine() {
        // Cancel previous subscriptions
        cancellables.removeAll()
        
        // Create a timer publisher
        Timer.publish(every: preferences.updateInterval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task {
                    await self?.fetchData()
                }
            }
            .store(in: &cancellables)
    }
    
    // Alternative implementation for network requests using Combine
    private func fetchDataWithCombine() {
        guard let url = URL(string: getEffectiveEndpoint()) else { return }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 15.0
        
        URLSession.shared.dataTaskPublisher(for: request)
            .map(\.data)
            .decode(type: EVCCState.self, decoder: JSONDecoder())
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    self?.isLoading = false
                    if case .failure(let error) = completion {
                        self?.error = error
                        debugLog("Network error: \(error.localizedDescription)", level: .error)
                    }
                },
                receiveValue: { [weak self] state in
                    self?.evccState = state
                    self?.error = nil
                    debugLog("Successfully received EVCC state")
                }
            )
            .store(in: &cancellables)
    }
    
    private func getEffectiveEndpoint() -> String {
        if !preferences.apiEndpoint.isEmpty {
            return preferences.apiEndpoint
        }
        return autoDiscoveredEndpoint ?? ""
    }
    
    private func startAutoDiscovery() {
        discovery.startDiscovery()
        
        // Use Combine timer instead of Timer.scheduledTimer
        Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .prefix(while: { [weak self] _ in
                guard let self = self else { return false }
                return self.discovery.isSearching || self.discovery.discoveredHosts.isEmpty
            })
            .sink { [weak self] _ in
                guard let self = self else { return }
                
                if !self.discovery.discoveredHosts.isEmpty {
                    let host = self.discovery.discoveredHosts.first!
                    self.autoDiscoveredEndpoint = "http://\(host.hostname):\(host.port)/api/state"
                    self.hasDiscoveredEndpoint = true
                    self.discovery.stopDiscovery()
                    
                    Task {
                        await self.fetchData()
                    }
                } else if !self.discovery.isSearching {
                    // Discovery finished with no results
                    self.error = NSError(domain: "EVCCDiscovery", code: 404, userInfo: [
                        NSLocalizedDescriptionKey: "No EVCC instances found. Please configure manually."
                    ])
                }
            }
            .store(in: &cancellables)
    }
    
    private func setupSleepWakeHandlers() {
        let nc = NSWorkspace.shared.notificationCenter
        
        // Handle system sleep
        nc.addObserver(
            self,
            selector: #selector(systemWillSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        
        // Handle system wake
        nc.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }
    
    @objc private func systemWillSleep() {
        debugLog("System will sleep notification received")
        isSystemSleeping = true
        stopPolling()
    }
    
    @objc private func systemDidWake() {
        debugLog("System did wake notification received")
        isSystemSleeping = false
        
        // Delay resuming to allow network to reconnect
        debugLog("Scheduling polling restart in 2 seconds")
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000) // 2 seconds
            if !isSystemSleeping {
                debugLog("Restarting polling after wake")
                startPolling()
            }
        }
    }
    
    deinit {
        debugLog("EVCCAPIClient deinit")
        pollingTask?.cancel()
        cancellables.removeAll()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}