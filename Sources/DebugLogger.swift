import Foundation
import os

class DebugLogger {
    static let shared = DebugLogger()
    
    private let logger = Logger(subsystem: "com.evcc.menubar", category: "EVCCMenuBar")
    private var logBuffer: [String] = []
    private let maxBufferSize = 500
    private let dateFormatter: DateFormatter
    
    private init() {
        dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    }
    
    func log(_ message: String, level: OSLogType = .info, function: String = #function, file: String = #file) {
        let timestamp = dateFormatter.string(from: Date())
        let fileName = URL(fileURLWithPath: file).lastPathComponent
        let logMessage = "[\(timestamp)] [\(fileName):\(function)] \(message)"
        
        // Log to system console
        logger.log(level: level, "\(message)")
        
        // Add to internal buffer
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.logBuffer.append(logMessage)
            if self.logBuffer.count > self.maxBufferSize {
                self.logBuffer.removeFirst()
            }
        }
        
        // Also log to file for persistent debugging
        logToFile(logMessage)
    }
    
    private func logToFile(_ message: String) {
        let fileManager = FileManager.default
        // Use a more accessible location for debugging
        let logsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("EVCCMenuBar-Logs")
        
        guard let logsDirectory = logsDirectory else { return }
        
        do {
            try fileManager.createDirectory(at: logsDirectory, withIntermediateDirectories: true)
            
            let logFile = logsDirectory.appendingPathComponent("evcc-menubar-debug.log")
            let messageWithNewline = message + "\n"
            
            if let data = messageWithNewline.data(using: .utf8) {
                if fileManager.fileExists(atPath: logFile.path) {
                    // Check file size and rotate if needed (10MB limit)
                    if let attributes = try? fileManager.attributesOfItem(atPath: logFile.path),
                       let fileSize = attributes[.size] as? Int,
                       fileSize > 10_000_000 {
                        // Rotate log file
                        let rotatedFile = logsDirectory.appendingPathComponent("evcc-menubar-debug.old.log")
                        try? fileManager.removeItem(at: rotatedFile)
                        try? fileManager.moveItem(at: logFile, to: rotatedFile)
                    }
                    
                    // Append to existing file
                    if let fileHandle = FileHandle(forWritingAtPath: logFile.path) {
                        fileHandle.seekToEndOfFile()
                        fileHandle.write(data)
                        fileHandle.closeFile()
                    }
                } else {
                    // Create new file
                    try data.write(to: logFile)
                }
            }
        } catch {
            // Silently fail - we don't want logging to crash the app
        }
    }
    
    func getRecentLogs() -> String {
        return logBuffer.joined(separator: "\n")
    }
    
    func clearLogs() {
        logBuffer.removeAll()
    }
}

// Convenience functions
func debugLog(_ message: String, level: OSLogType = .info, function: String = #function, file: String = #file) {
    DebugLogger.shared.log(message, level: level, function: function, file: file)
}