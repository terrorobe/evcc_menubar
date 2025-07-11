import SwiftUI
import AppKit
import Combine
import os

class StatusBarController: NSObject, ObservableObject {
    private var statusItem: NSStatusItem?
    private var apiClient = EVCCAPIClient()
    private var preferences = UserPreferences.shared
    private var cancellables = Set<AnyCancellable>()
    private var loadingTimer: Timer?
    private var loadingStep = 0
    private var preferencesWindow: NSWindow?
    
    override init() {
        super.init()
        debugLog("StatusBarController init")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        // Set the icon
        if let button = statusItem?.button {
            button.image = NSImage.createMenuBarIcon()
            button.imagePosition = .imageLeading
        }
        
        setupMenu()
        
        // Subscribe to API updates
        apiClient.$evccState
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateDisplay()
            }
            .store(in: &cancellables)
        
        // Subscribe to preference changes
        NotificationCenter.default.publisher(for: Notification.Name("PreferencesChanged"))
            .sink { [weak self] _ in
                guard let self = self else { return }
                debugLog("Preferences changed, recreating API client")
                self.preferences = UserPreferences.load()
                self.apiClient.stopPolling()
                
                // Clear old subscriptions for this API client
                self.cancellables.removeAll()
                
                debugLog("Creating new API client instance")
                self.apiClient = EVCCAPIClient()
                self.apiClient.$evccState
                    .receive(on: RunLoop.main)
                    .sink { [weak self] _ in
                        self?.updateDisplay()
                    }
                    .store(in: &self.cancellables)
            }
            .store(in: &cancellables)
        
        // Subscribe to API state changes
        NotificationCenter.default.publisher(for: Notification.Name("APIStateChanged"))
            .sink { [weak self] _ in
                self?.updateDisplay()
            }
            .store(in: &cancellables)
    }
    
    func setupMenu() {
        let menu = NSMenu()
        statusItem?.menu = menu
        updateMenu()
    }
    
    func updateMenu() {
        guard let menu = statusItem?.menu else { return }
        menu.removeAllItems()
        
        if let state = apiClient.evccState?.result {
            // Energy flow header with bold style
            let headerItem = NSMenuItem(title: "Energy Flow", action: nil, keyEquivalent: "")
            headerItem.attributedTitle = NSAttributedString(
                string: "Energy Flow",
                attributes: [
                    .font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize),
                    .foregroundColor: NSColor.controlTextColor
                ]
            )
            menu.addItem(headerItem)
            menu.addItem(NSMenuItem.separator())
            
            // Detailed view - use attributed strings with tab stops for proper alignment
            if let pvPower = state.pvPower {
                let item = NSMenuItem(title: "", action: #selector(doNothing), keyEquivalent: "")
                item.attributedTitle = createAlignedString(label: "☀️ Production:", value: formatPowerValue(pvPower))
                item.target = self
                menu.addItem(item)
            }
            
            if let homePower = state.homePower {
                let item = NSMenuItem(title: "", action: #selector(doNothing), keyEquivalent: "")
                item.attributedTitle = createAlignedString(label: "🏠 House:", value: formatPowerValue(homePower))
                item.target = self
                menu.addItem(item)
            }
            
            let loadpointPower = state.loadpoints?.compactMap { $0.chargePower }.reduce(0, +) ?? 0
            let loadpointItem = NSMenuItem(title: "", action: #selector(doNothing), keyEquivalent: "")
            loadpointItem.attributedTitle = createAlignedString(label: "🚗 Loadpoints:", value: formatPowerValue(loadpointPower))
            loadpointItem.target = self
            menu.addItem(loadpointItem)
            
            if let gridPower = state.effectiveGridPower {
                let item = NSMenuItem(title: "", action: #selector(doNothing), keyEquivalent: "")
                item.attributedTitle = createAlignedString(label: "🔌 Grid:", value: formatPowerValue(gridPower))
                item.target = self
                menu.addItem(item)
            }
            
            if let batteryPower = state.batteryPower {
                let powerKW = abs(batteryPower) / 1000
                let arrow: String
                let batteryLabel: String
                
                if powerKW < 0.05 { // Less than 50W, consider it idle
                    arrow = ""
                    batteryLabel = "🔋 Battery:"
                } else if batteryPower > 0 {
                    arrow = " ⬇️"
                    batteryLabel = "🔋 Discharge:\(arrow)"
                } else {
                    arrow = " ⬆️"
                    batteryLabel = "🔋 Charge:\(arrow)"
                }
                
                let item = NSMenuItem(title: "", action: #selector(doNothing), keyEquivalent: "")
                item.attributedTitle = createAlignedString(label: batteryLabel, value: formatPowerValue(abs(batteryPower)))
                item.target = self
                menu.addItem(item)
            }
            
            menu.addItem(NSMenuItem.separator())
            
            if let batterySoc = state.batterySoc {
                let item = NSMenuItem(title: "", action: #selector(doNothing), keyEquivalent: "")
                item.attributedTitle = createAlignedString(label: "🔋 Battery SoC:", value: String(format: "%.0f%%", batterySoc))
                item.target = self
                menu.addItem(item)
            }
        } else if let error = apiClient.error {
            menu.addItem(NSMenuItem(title: "Error: \(error.localizedDescription)", action: nil, keyEquivalent: ""))
        } else if apiClient.isLoading {
            menu.addItem(NSMenuItem(title: "Loading...", action: nil, keyEquivalent: ""))
        }
        
        
        menu.addItem(NSMenuItem.separator())
        
        let preferencesItem = NSMenuItem(title: "Preferences...", action: #selector(showPreferences), keyEquivalent: ",")
        preferencesItem.target = self
        menu.addItem(preferencesItem)
        
        let refreshItem = NSMenuItem(title: "Refresh", action: #selector(refresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)
        
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }
    
    func updateDisplay() {
        debugLog("updateDisplay called - has state: \(apiClient.evccState?.result != nil), isLoading: \(apiClient.isLoading)")
        
        guard let state = apiClient.evccState?.result else {
            // Show different indicators for different states
            if apiClient.isLoading && apiClient.evccState == nil {
                let hostname = preferences.hostname
                let hasManualHostname = !hostname.isEmpty
                
                if !hasManualHostname && !apiClient.hasDiscoveredEndpoint {
                    startLoadingAnimation(type: .discovery)
                } else {
 
                    startLoadingAnimation(type: .connecting)
                }
            } else {
                stopLoadingAnimation()
                if apiClient.error != nil {
                    statusItem?.button?.title = "EVCC ⚠️"
                } else {
                    statusItem?.button?.title = "EVCC ..."
                }
            }
            updateMenu()
            return
        }
        
        var components: [String] = []
        
        // PV Power
        if preferences.showPV, let pvPower = state.pvPower {
            let value = pvPower / 1000
            if !preferences.hideZeroValues || value > 0.05 {
                components.append(formatValue("☀️", value))
            }
        }
        
        // Battery
        if preferences.showBattery {
            if let batterySoc = state.batterySoc, let batteryPower = state.batteryPower {
                let power = abs(batteryPower / 1000)
                // Show battery if SOC > 0 OR if there's significant power flow (charging/discharging)
                if batterySoc > 0 || abs(batteryPower) > 50 {
                    let arrow = abs(batteryPower) > 50 ? (batteryPower < 0 ? "↑" : "↓") : ""
                    if !preferences.hideZeroValues || power > 0.05 {
                        components.append("🔋\(arrow)\(Int(batterySoc))%/\(formatNumber(power))")
                    } else {
                        components.append("🔋\(Int(batterySoc))%")
                    }
                }
            }
        }
        
        // House consumption
        if preferences.showHome, let homePower = state.homePower {
            let value = homePower / 1000
            if !preferences.hideZeroValues || value > 0.05 {
                components.append(formatValue("🏠", value))
            }
        }
        
        // Loadpoints
        if preferences.showLoadpoints {
            let loadpointPower = state.loadpoints?.compactMap { $0.chargePower }.reduce(0, +) ?? 0
            let value = loadpointPower / 1000
            if !preferences.hideZeroValues || value > 0.05 {
                components.append(formatValue("🚗", value))
            }
        }
        
        // Grid
        if preferences.showGrid, let gridPower = state.effectiveGridPower {
            let value = gridPower / 1000
            if !preferences.hideZeroValues || abs(value) > 0.05 {
                components.append(formatValue("🔌", value))
            }
        }
        
        stopLoadingAnimation()
        let displayText = components.joined(separator: " ")
        debugLog("Updating display with: \(displayText.isEmpty ? "[empty]" : displayText)")
        statusItem?.button?.title = displayText
        updateMenu()
    }
    
    private func formatValue(_ emoji: String, _ value: Double) -> String {
        return "\(emoji)\(formatNumber(value))"
    }
    
    private func formatNumber(_ value: Double) -> String {
        if preferences.removeZeroDecimals && value == floor(value) {
            return String(format: "%.0f", value)
        } else {
            return String(format: "%.1f", value)
        }
    }
    
    private func formatPowerValue(_ power: Double) -> String {
        let value = power / 1000
        return "\(formatNumber(value)) kW"
    }
    
    @objc func refresh() {
        apiClient.fetchData()
    }
    
    @objc func doNothing() {
        // Empty action for display-only menu items
    }
    
    private func createAlignedString(label: String, value: String) -> NSAttributedString {
        // Create paragraph style with right-aligned tab stop
        let paragraphStyle = NSMutableParagraphStyle()
        let tabStop = NSTextTab(textAlignment: .right, location: 160, options: [:])
        paragraphStyle.tabStops = [tabStop]
        
        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: NSColor.controlTextColor,
            .paragraphStyle: paragraphStyle
        ]
        
        let valueAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium),
            .foregroundColor: NSColor.controlTextColor,
            .paragraphStyle: paragraphStyle
        ]
        
        let attributedString = NSMutableAttributedString(string: label, attributes: labelAttributes)
        attributedString.append(NSAttributedString(string: "\t", attributes: labelAttributes)) // tab character
        attributedString.append(NSAttributedString(string: value, attributes: valueAttributes))
        
        return attributedString
    }
    
    enum LoadingType {
        case discovery, connecting
    }
    
    private func startLoadingAnimation(type: LoadingType = .connecting) {
        guard loadingTimer == nil else {
            debugLog("Loading animation already running, skipping")
            return
        }
        
        debugLog("Starting loading animation: \(type)")
        loadingStep = 0
        loadingTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            
            let loadingChars: [String]
            let prefix: String
            
            switch type {
            case .discovery:
                loadingChars = ["🔍", "🔎", "📡", "🔍", "🔎", "📡"]
                prefix = "EVCC"
            case .connecting:
                loadingChars = ["⋯", "⋰", "⋱", "⋲", "⋳", "⋴", "⋵", "⋶"]
                prefix = "EVCC"
            }
            
            self.statusItem?.button?.title = "\(prefix) \(loadingChars[self.loadingStep % loadingChars.count])"
            self.loadingStep += 1
        }
    }
    
    private func stopLoadingAnimation() {
        if loadingTimer != nil {
            debugLog("Stopping loading animation")
        }
        loadingTimer?.invalidate()
        loadingTimer = nil
        loadingStep = 0
    }
    
    @objc func showPreferences() {
        if preferencesWindow == nil {
            preferencesWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 450, height: 500),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            preferencesWindow?.title = "EVCC MenuBar Preferences"
            preferencesWindow?.center()
            preferencesWindow?.contentView = NSHostingView(rootView: PreferencesView())
            
            // Prevent window close from terminating app
            preferencesWindow?.isReleasedWhenClosed = false
            preferencesWindow?.delegate = self
        }
        
        preferencesWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    deinit {
        debugLog("StatusBarController deinit")
        loadingTimer?.invalidate()
        apiClient.stopPolling()
    }
}

extension StatusBarController: NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide the window instead of closing it to prevent app termination
        sender.orderOut(nil)
        return false
    }
}