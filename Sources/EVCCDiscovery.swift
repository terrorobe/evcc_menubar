import Foundation

class EVCCDiscovery: NSObject, ObservableObject {
    @Published var discoveredHosts: [(hostname: String, port: Int)] = []
    @Published var isSearching = false
    @Published var debugMessages: [String] = []
    
    private var serviceBrowser: NetServiceBrowser?
    private var resolvers: [NetService] = []
    
    func startDiscovery() {
        isSearching = true
        discoveredHosts = []
        debugMessages = []
        addDebugMessage("Starting discovery for evcc._http._tcp.local")
        
        serviceBrowser = NetServiceBrowser()
        serviceBrowser?.delegate = self
        serviceBrowser?.searchForServices(ofType: "_http._tcp", inDomain: "local")
        
        
        // Stop discovery after 10 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.stopDiscovery()
        }
    }
    
    func stopDiscovery() {
        addDebugMessage("Stopping discovery")
        serviceBrowser?.stop()
        serviceBrowser = nil
        
        for resolver in resolvers {
            resolver.stop()
        }
        resolvers.removeAll()
        
        isSearching = false
    }
    
    private func addDebugMessage(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        DispatchQueue.main.async {
                self.debugMessages.append("[\(timestamp)] \(message)")
        }
    }
}

extension EVCCDiscovery: NetServiceBrowserDelegate {
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        addDebugMessage("Found service: \(service.name).\(service.type)\(service.domain)")
        
        // Look specifically for "evcc" service
        if service.name.lowercased() == "evcc" {
            addDebugMessage("Found EVCC service, attempting to resolve...")
            
            let resolver = service
            resolver.delegate = self
            resolvers.append(resolver)
            resolver.resolve(withTimeout: 5.0)
        } else {
            addDebugMessage("Skipping non-EVCC service: \(service.name)")
        }
    }
    
    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        addDebugMessage("Service removed: \(service.name)")
    }
    
    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String : NSNumber]) {
        addDebugMessage("Browser error: \(errorDict)")
        isSearching = false
    }
}

extension EVCCDiscovery: NetServiceDelegate {
    func netServiceDidResolveAddress(_ sender: NetService) {
        addDebugMessage("Resolved: \(sender.name) at \(sender.hostName ?? "unknown"):\(sender.port)")
        
        if let hostname = sender.hostName {
            let host = (hostname: hostname, port: sender.port)
            if !discoveredHosts.contains(where: { $0.hostname == hostname && $0.port == sender.port }) {
                discoveredHosts.append(host)
                addDebugMessage("Added host: \(hostname):\(sender.port)")
            }
        }
        
        sender.stop()
        if let index = resolvers.firstIndex(of: sender) {
            resolvers.remove(at: index)
        }
    }
    
    func netService(_ sender: NetService, didNotResolve errorDict: [String : NSNumber]) {
        addDebugMessage("Failed to resolve \(sender.name): \(errorDict)")
        
        sender.stop()
        if let index = resolvers.firstIndex(of: sender) {
            resolvers.remove(at: index)
        }
    }
}