import SwiftUI
import AppKit

extension Color {
    /// Adaptive green with good contrast on both light and dark backgrounds.
    /// Light mode uses a darker forest green for readability on translucent/light surfaces.
    /// Dark mode uses a bright green close to the system default.
    static let adaptiveGreen = Color(nsColor: .adaptiveGreen)

    /// Opaque adaptive background for the menu bar popover and detached panel.
    /// Avoids behind-window vibrancy washing out dark mode over bright windows
    /// or double-compositing with macOS 26/27 Liquid Glass popovers.
    static let popoverBackground = Color(nsColor: .popoverBackground)
}

extension NSColor {
    /// Adaptive green with good contrast on both light and dark backgrounds.
    static let adaptiveGreen = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(red: 60/255, green: 199/255, blue: 95/255, alpha: 1.0)
        } else {
            return NSColor(red: 27/255, green: 107/255, blue: 52/255, alpha: 1.0)
        }
    }

    /// Opaque adaptive background for the menu bar popover and detached panel.
    static let popoverBackground = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 30/255, green: 30/255, blue: 33/255, alpha: 1.0)
        } else {
            return NSColor(srgbRed: 246/255, green: 246/255, blue: 248/255, alpha: 1.0)
        }
    }
}
