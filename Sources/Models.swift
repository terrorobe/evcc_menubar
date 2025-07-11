import Foundation

struct EVCCState: Codable {
    let result: Result
    
    struct Result: Codable {
        let battery: [Battery]?
        let batterySoc: Double?
        let batteryPower: Double?
        let gridPower: Double?
        let homePower: Double?
        let pvPower: Double?
        let loadpoints: [Loadpoint]?
        
        // Alternative field names for grid power
        let gridCurrentPower: Double?
        let grid: Grid?
        let gridExport: Double?
        let gridImport: Double?
        
        enum CodingKeys: String, CodingKey {
            case battery, batterySoc, batteryPower, gridPower, homePower, pvPower, loadpoints
            case gridCurrentPower = "gridCurrentPower"
            case grid = "grid"
            case gridExport = "gridExport"
            case gridImport = "gridImport"
        }
        
        // Computed property to get grid power from any available field
        var effectiveGridPower: Double? {
            return gridPower ?? gridCurrentPower ?? grid?.power ?? (gridExport != nil ? gridExport : gridImport)
        }
    }
    
    struct Battery: Codable {
        let soc: Double?
        let power: Double?
    }
    
    struct Grid: Codable {
        let power: Double?
        let energy: Double?
    }
    
    struct Loadpoint: Codable {
        let chargePower: Double?
    }
}

struct UserPreferences: Codable, Equatable {
    var showPV: Bool = true
    var showBattery: Bool = true
    var showHome: Bool = true
    var showLoadpoints: Bool = true
    var showGrid: Bool = true
    var hideZeroValues: Bool = true
    var removeZeroDecimals: Bool = true
    var updateInterval: TimeInterval = 5.0
    var hostname: String = ""
    var port: Int = 7070
    
    var apiEndpoint: String {
        if hostname.isEmpty {
            return "" // Will trigger auto-discovery
        }
        return "http://\(hostname):\(port)/api/state"
    }
    
    static let shared = UserPreferences.load()
    
    static func load() -> UserPreferences {
        if let data = UserDefaults.standard.data(forKey: "EVCCMenuBarPreferences"),
           let prefs = try? JSONDecoder().decode(UserPreferences.self, from: data) {
            return prefs
        }
        return UserPreferences()
    }
    
    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "EVCCMenuBarPreferences")
        }
    }
}