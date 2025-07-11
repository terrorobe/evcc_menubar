import SwiftUI

@main
struct EVCCMenuBarApp: App {
    @StateObject private var statusBarController = StatusBarController()
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class PreferencesViewModel: ObservableObject {
    @Published var preferences = UserPreferences.shared
    @Published var discovery = EVCCDiscovery()
    
    func save() {
        preferences.save()
        NotificationCenter.default.post(name: Notification.Name("PreferencesChanged"), object: nil)
    }
    
    func startDiscovery() {
        
        // Add an immediate test message
        discovery.debugMessages.append("[TEST] Discover button clicked!")
        discovery.objectWillChange.send()
        
        discovery.startDiscovery()
    }
}

struct PreferencesView: View {
    @StateObject private var viewModel = PreferencesViewModel()
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Display Options")
                    .font(.headline)
                
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Show Solar Production", isOn: $viewModel.preferences.showPV)
                    Toggle("Show Battery", isOn: $viewModel.preferences.showBattery)
                    Toggle("Show House Consumption", isOn: $viewModel.preferences.showHome)
                    Toggle("Show Loadpoints (EV Charging)", isOn: $viewModel.preferences.showLoadpoints)
                    Toggle("Show Grid Power", isOn: $viewModel.preferences.showGrid)
                }
                
                Text("Formatting")
                    .font(.headline)
                    .padding(.top, 8)
                
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Hide Zero Values", isOn: $viewModel.preferences.hideZeroValues)
                    Toggle("Remove .0 Decimals", isOn: $viewModel.preferences.removeZeroDecimals)
                }
                
                Text("Connection")
                    .font(.headline)
                    .padding(.top, 8)
                
                ConnectionSettingsView(viewModel: viewModel)
            }
            .padding()
            
            Divider()
            
            HStack {
                Spacer()
                Button("Save") {
                    viewModel.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .padding()
            }
        }
        .frame(width: 450, height: 500)
    }
}

struct ConnectionSettingsView: View {
    @ObservedObject var viewModel: PreferencesViewModel
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Hostname:")
                    .frame(width: 100, alignment: .leading)
                TextField("Auto-discover or enter hostname", text: $viewModel.preferences.hostname)
                    .textFieldStyle(.roundedBorder)
                Button("Discover") {
                    viewModel.startDiscovery()
                }
                .disabled(viewModel.discovery.isSearching)
            }
            
            DiscoveredHostsView(discovery: viewModel.discovery, preferences: $viewModel.preferences)
            DebugView(discovery: viewModel.discovery)
            
            HStack {
                Text("Port:")
                    .frame(width: 100, alignment: .leading)
                TextField("7070", value: $viewModel.preferences.port, format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                Spacer()
            }
            
            HStack {
                Text("Update Interval:")
                    .frame(width: 100, alignment: .leading)
                Stepper("\(Int(viewModel.preferences.updateInterval)) seconds", 
                       value: $viewModel.preferences.updateInterval, 
                       in: 1...60, 
                       step: 1)
            }
        }
    }
}

struct DiscoveredHostsView: View {
    @ObservedObject var discovery: EVCCDiscovery
    @Binding var preferences: UserPreferences
    
    var body: some View {
        if !discovery.discoveredHosts.isEmpty {
            Text("Discovered EVCC hosts:")
                .font(.caption)
                .foregroundColor(.secondary)
            
            ForEach(discovery.discoveredHosts, id: \.hostname) { host in
                HStack {
                    Button("\(host.hostname):\(host.port)") {
                        preferences.hostname = host.hostname
                        preferences.port = host.port
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(.blue)
                    Spacer()
                }
                .padding(.leading, 20)
            }
        }
    }
}

struct DebugView: View {
    @ObservedObject var discovery: EVCCDiscovery
    
    var body: some View {
        if !discovery.debugMessages.isEmpty {
            Text("Discovery Debug:")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.top, 8)
            
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(discovery.debugMessages, id: \.self) { message in
                        Text(message)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 100)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(4)
        }
    }
}
