import Foundation
import Cocoa
import os

class EVCCAPIClient: ObservableObject {
    @Published var evccState: EVCCState?
    @Published var isLoading = false
    @Published var error: Error?
    @Published var hasDiscoveredEndpoint = false
    
    private var timer: Timer?
    private var preferences = UserPreferences.shared
    private var discovery = EVCCDiscovery()
    private var autoDiscoveredEndpoint: String?
    private var currentDataTask: URLSessionDataTask?
    private var isSystemSleeping = false
    
    init() {
        debugLog("EVCCAPIClient init")
        setupSleepWakeHandlers()
        startPolling()
    }
    
    func startPolling() {
        debugLog("startPolling called - existing timer: \(timer != nil)")
        
        // Ensure any existing timer is stopped first
        if timer != nil {
            debugLog("WARNING: Timer already exists, invalidating first")
            timer?.invalidate()
            timer = nil
        }
        
        preferences = UserPreferences.load()
        debugLog("Loaded preferences - updateInterval: \(preferences.updateInterval)s")
        
        fetchData()
        timer = Timer.scheduledTimer(withTimeInterval: preferences.updateInterval, repeats: true) { _ in
            self.fetchData()
        }
        debugLog("Timer started with interval: \(preferences.updateInterval)s")
    }
    
    func stopPolling() {
        debugLog("stopPolling called - timer exists: \(timer != nil), dataTask exists: \(currentDataTask != nil)")
        timer?.invalidate()
        timer = nil
        currentDataTask?.cancel()
        currentDataTask = nil
        debugLog("Polling stopped")
    }
    
    func fetchData() {
        // Skip fetching if system is sleeping
        guard !isSystemSleeping else {
            debugLog("fetchData skipped - system is sleeping")
            return
        }
        
        debugLog("fetchData called")
        
        // Cancel any existing request
        if currentDataTask != nil {
            debugLog("Cancelling existing request")
            currentDataTask?.cancel()
            currentDataTask = nil
        }
        
        let endpoint = getEffectiveEndpoint()
        debugLog("Effective endpoint: \(endpoint.isEmpty ? "[empty]" : endpoint)")
        
        guard !endpoint.isEmpty, let url = URL(string: endpoint) else {
            // No endpoint available, try auto-discovery
            if autoDiscoveredEndpoint == nil {
                debugLog("No endpoint configured, starting auto-discovery")
                isLoading = true  // Set loading state for discovery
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
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Notification.Name("APIStateChanged"), object: nil)
        }
        
        // Configure request with timeout
        var request = URLRequest(url: url)
        request.timeoutInterval = 15.0
        
        currentDataTask = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                
                // Clear the task reference
                self.currentDataTask = nil
                self.isLoading = false
                
                if let error = error {
                    // Don't log cancellation as an error
                    if (error as NSError).code == NSURLErrorCancelled {
                        debugLog("Network request was cancelled")
                    } else {
                        debugLog("Network error: \(error.localizedDescription)", level: .error)
                        self.error = error
                    }
                    return
                }
                
                guard let data = data else {
                    debugLog("No data received from API", level: .error)
                    return
                }
                
                debugLog("Received data: \(data.count) bytes")
                
                do {
                    let state = try JSONDecoder().decode(EVCCState.self, from: data)
                    self.evccState = state
                    self.error = nil  // Clear any previous errors
                    debugLog("Successfully decoded EVCC state")
                } catch {
                    debugLog("Decoding error: \(error.localizedDescription)", level: .error)
                    self.error = error
                }
            }
        }
        currentDataTask?.resume()
        debugLog("Network request started")
    }
    
    private func getEffectiveEndpoint() -> String {
        if !preferences.apiEndpoint.isEmpty {
            return preferences.apiEndpoint
        }
        return autoDiscoveredEndpoint ?? ""
    }
    
    private func startAutoDiscovery() {
        discovery.startDiscovery()
        
        // Monitor discovery results
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            
            if !self.discovery.discoveredHosts.isEmpty {
                let host = self.discovery.discoveredHosts.first!
                self.autoDiscoveredEndpoint = "http://\(host.hostname):\(host.port)/api/state"
                self.hasDiscoveredEndpoint = true
                timer.invalidate()
                self.discovery.stopDiscovery()
                
                self.fetchData()
            } else if !self.discovery.isSearching {
                // Discovery finished with no results
                timer.invalidate()
                self.error = NSError(domain: "EVCCDiscovery", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "No EVCC instances found. Please configure manually."
                ])
            }
        }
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self else {
                debugLog("Self deallocated, skipping restart", level: .error)
                return
            }
            debugLog("Restarting polling after wake")
            self.startPolling()
        }
    }
    
    deinit {
        debugLog("EVCCAPIClient deinit")
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}