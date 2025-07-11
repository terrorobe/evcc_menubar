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
            addEnergyFlowHeader(to: menu)
            addEnergyFlowItems(state: state, to: menu)
            addBatteryStatus(state: state, to: menu)
        } else if let error = apiClient.error {
            menu.addItem(NSMenuItem(title: "Error: \(error.localizedDescription)", action: nil, keyEquivalent: ""))
        } else if apiClient.isLoading {
            menu.addItem(NSMenuItem(title: "Loading...", action: nil, keyEquivalent: ""))
        }
        
        addStandardMenuItems(to: menu)
    }
    
    private func addEnergyFlowHeader(to menu: NSMenu) {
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
    }
    
    private func addEnergyFlowItems(state: EVCCState.Result, to menu: NSMenu) {
        if let pvPower = state.pvPower {
            addMenuItem(to: menu, label: "☀️ Production:", value: formatPowerValue(pvPower))
        }
        
        if let homePower = state.homePower {
            addMenuItem(to: menu, label: "🏠 House:", value: formatPowerValue(homePower))
        }
        
        let loadpointPower = state.loadpoints?.compactMap { $0.chargePower }.reduce(0, +) ?? 0
        addMenuItem(to: menu, label: "🚗 Loadpoints:", value: formatPowerValue(loadpointPower))
        
        if let gridPower = state.effectiveGridPower {
            addMenuItem(to: menu, label: "🔌 Grid:", value: formatPowerValue(gridPower))
        }
        
        if let batteryPower = state.batteryPower {
            addBatteryPowerItem(batteryPower: batteryPower, to: menu)
        }
    }
    
    private func addBatteryPowerItem(batteryPower: Double, to menu: NSMenu) {
        let powerKW = abs(batteryPower) / 1000
        let batteryLabel: String
        
        if powerKW < 0.05 {
            batteryLabel = "🔋 Battery:"
        } else if batteryPower > 0 {
            batteryLabel = "🔋 Discharge: ⬇️"
        } else {
            batteryLabel = "🔋 Charge: ⬆️"
        }
        
        addMenuItem(to: menu, label: batteryLabel, value: formatPowerValue(abs(batteryPower)))
    }
    
    private func addBatteryStatus(state: EVCCState.Result, to menu: NSMenu) {
        if let batterySoc = state.batterySoc {
            menu.addItem(NSMenuItem.separator())
            addMenuItem(to: menu, label: "🔋 Battery SoC:", value: String(format: "%.0f%%", batterySoc))
        }
    }
    
    private func addMenuItem(to menu: NSMenu, label: String, value: String) {
        let item = NSMenuItem(title: "", action: #selector(doNothing), keyEquivalent: "")
        item.attributedTitle = createAlignedString(label: label, value: value)
        item.target = self
        menu.addItem(item)
    }
    
    private func addStandardMenuItems(to menu: NSMenu) {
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
            handleNoStateDisplay()
            updateMenu()
            return
        }
        
        let displayText = buildDisplayText(from: state)
        stopLoadingAnimation()
        debugLog("Updating display with: \(displayText.isEmpty ? "[empty]" : displayText)")
        statusItem?.button?.title = displayText
        updateMenu()
    }
    
    private func handleNoStateDisplay() {
        if apiClient.isLoading && apiClient.evccState == nil {
            let hasManualHostname = !preferences.hostname.isEmpty
            let loadingType: LoadingType = (!hasManualHostname && !apiClient.hasDiscoveredEndpoint) ? .discovery : .connecting
            startLoadingAnimation(type: loadingType)
        } else {
            stopLoadingAnimation()
            statusItem?.button?.title = apiClient.error != nil ? "EVCC ⚠️" : "EVCC ..."
        }
    }
    
    private func buildDisplayText(from state: EVCCState.Result) -> String {
        var components: [String] = []
        
        // PV Power
        if let pvComponent = buildPVComponent(state: state) {
            components.append(pvComponent)
        }
        
        // Battery
        if let batteryComponent = buildBatteryComponent(state: state) {
            components.append(batteryComponent)
        }
        
        // House consumption
        if let homeComponent = buildHomeComponent(state: state) {
            components.append(homeComponent)
        }
        
        // Loadpoints
        if let loadpointComponent = buildLoadpointComponent(state: state) {
            components.append(loadpointComponent)
        }
        
        // Grid
        if let gridComponent = buildGridComponent(state: state) {
            components.append(gridComponent)
        }
        
        return components.joined(separator: " ")
    }
    
    private func buildPVComponent(state: EVCCState.Result) -> String? {
        guard preferences.showPV, let pvPower = state.pvPower else { return nil }
        let value = pvPower / 1000
        return (!preferences.hideZeroValues || value > 0.05) ? formatValue("☀️", value) : nil
    }
    
    private func buildBatteryComponent(state: EVCCState.Result) -> String? {
        guard preferences.showBattery,
              let batterySoc = state.batterySoc,
              let batteryPower = state.batteryPower else { return nil }
        
        let power = abs(batteryPower / 1000)
        guard batterySoc > 0 || abs(batteryPower) > 50 else { return nil }
        
        let arrow = abs(batteryPower) > 50 ? (batteryPower < 0 ? "↑" : "↓") : ""
        if !preferences.hideZeroValues || power > 0.05 {
            return "🔋\(arrow)\(Int(batterySoc))%/\(formatNumber(power))"
        } else {
            return "🔋\(Int(batterySoc))%"
        }
    }
    
    private func buildHomeComponent(state: EVCCState.Result) -> String? {
        guard preferences.showHome, let homePower = state.homePower else { return nil }
        let value = homePower / 1000
        return (!preferences.hideZeroValues || value > 0.05) ? formatValue("🏠", value) : nil
    }
    
    private func buildLoadpointComponent(state: EVCCState.Result) -> String? {
        guard preferences.showLoadpoints else { return nil }
        let loadpointPower = state.loadpoints?.compactMap { $0.chargePower }.reduce(0, +) ?? 0
        let value = loadpointPower / 1000
        return (!preferences.hideZeroValues || value > 0.05) ? formatValue("🚗", value) : nil
    }
    
    private func buildGridComponent(state: EVCCState.Result) -> String? {
        guard preferences.showGrid, let gridPower = state.effectiveGridPower else { return nil }
        let value = gridPower / 1000
        return (!preferences.hideZeroValues || abs(value) > 0.05) ? formatValue("🔌", value) : nil
    }
    
    private func formatValue(_ emoji: String, _ value: Double) -> String {
        "\(emoji)\(formatNumber(value))"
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
        Task {
            await apiClient.fetchData()
        }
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
