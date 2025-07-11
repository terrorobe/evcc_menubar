import AppKit
import Foundation

extension NSImage {
    static func createMenuBarIcon() -> NSImage {
        // Load the PNG file from the app bundle - try multiple methods
        var image: NSImage?
        
        // Method 1: Try by name
        image = NSImage(named: "evcc_favicon")
        
        // Method 2: Try explicit path
        if image == nil {
            if let resourcePath = Bundle.main.resourcePath {
                let imagePath = resourcePath + "/evcc_favicon.png"
                image = NSImage(contentsOfFile: imagePath)
            }
        }
        
        // Method 3: Try URL method
        if image == nil {
            image = Bundle.main.url(forResource: "evcc_favicon", withExtension: "png")
                .flatMap { NSImage(contentsOf: $0) }
        }
        
        if let loadedImage = image {
            
            // Resize the image to appropriate menubar size
            let targetSize = NSSize(width: 18, height: 18)
            let resizedImage = NSImage(size: targetSize)
            
            resizedImage.lockFocus()
            loadedImage.draw(in: NSRect(origin: .zero, size: targetSize),
                      from: NSRect(origin: .zero, size: loadedImage.size),
                      operation: .copy,
                      fraction: 1.0)
            resizedImage.unlockFocus()
            
            // Don't make it a template so it keeps the original green color
            resizedImage.isTemplate = false
            return resizedImage
        }
        
        // If PNG loading fails, return a simple system icon
        return NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "EVCC") ?? NSImage()
    }
}
