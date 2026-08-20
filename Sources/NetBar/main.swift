import Cocoa
import Darwin

// MARK: - Network stats

/// Returns cumulative bytes received and sent across every active,
/// non-loopback interface (Ethernet, Wi-Fi, etc.).
///
/// `getifaddrs` populates `ifa_data` with a pointer to `struct if_data`
/// (per `<net/if_var.h>` in the macOS SDK). In that struct the byte
/// counters live at offsets 40 and 44 and are `UInt32`:
///   0   ifi_type..ifi_unused1 (8 × u_char)
///   8   ifi_mtu        (u32)
///  12   ifi_metric     (u32)
///  16   ifi_baudrate   (u32)
///  20   ifi_ipackets   (u32) … 36 ifi_collisions (u32)
///  40   ifi_ibytes     (u32)
///  44   ifi_obytes     (u32)
/// We read the raw bytes rather than casting the `void*` to an `if_data`
/// value so we don't depend on Swift's view of the struct layout.
func getNetworkStats() -> (bytesIn: UInt64, bytesOut: UInt64) {
    var bytesIn: UInt64 = 0
    var bytesOut: UInt64 = 0

    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
        return (0, 0)
    }
    defer { freeifaddrs(ifaddr) }

    @inline(__always) func readU32(_ p: UnsafeRawPointer, _ off: Int) -> UInt32 {
        var v: UInt32 = 0
        let bp = p.advanced(by: off).assumingMemoryBound(to: UInt8.self)
        for k in 0..<4 { v |= UInt32(bp[k]) << (8 * k) }
        return v
    }

    var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
    while let interface = ptr?.pointee {
        let flags = Int32(interface.ifa_flags)
        // Only count Ethernet-class interfaces (en0 = Wi-Fi,
        // en1+ = Ethernet/Thunderbolt/USB adapters). This skips loopback
        // (lo0), VPN tunnels (utun*), Apple Wireless Direct Link (awdl0),
        // low-latency WLAN (llw0) and bridge interfaces — and, importantly,
        // avoids double-counting VPN traffic that already passes through en*.
        if strncmp(interface.ifa_name, "en", 2) == 0 &&
           (flags & IFF_LOOPBACK) == 0 &&
           (flags & IFF_UP) != 0,
           let data = interface.ifa_data {
            bytesIn  += UInt64(readU32(data, 40))
            bytesOut += UInt64(readU32(data, 44))
        }
        ptr = interface.ifa_next
    }

    return (bytesIn, bytesOut)
}

// MARK: - Icon cache

private enum Icons {
    private static var cache: [Int: NSImage] = [:]

    static func image(for level: Int) -> NSImage {
        let l = max(0, min(3, level))
        if let img = cache[l] { return img }
        let img = draw(level: l)
        cache[l] = img
        return img
    }

    /// Pre-render every level so the first transition is allocation-free.
    static func warm() {
        for l in 0...3 { _ = image(for: l) }
    }

    private static func draw(level: Int) -> NSImage {
        let size = NSSize(width: 22, height: 16)
        let image = NSImage(size: size)
        image.lockFocus()

        let barWidth: CGFloat = 3.5
        let spacing:  CGFloat = 1.5
        let totalWidth = CGFloat(4) * barWidth + CGFloat(3) * spacing
        let startX = (size.width - totalWidth) / 2
        let baseY: CGFloat = 1
        let heights: [CGFloat] = [8, 10, 12, 14]

        let active   = NSColor.labelColor
        let inactive = NSColor.tertiaryLabelColor

        for i in 0..<4 {
            let x = startX + CGFloat(i) * (barWidth + spacing)
            let h = heights[i]
            let rect = NSRect(x: x, y: baseY, width: barWidth, height: h)
            let path = NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1)
            (i < level ? active : inactive).setFill()
            path.fill()
        }

        image.unlockFocus()
        return image
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    // Polling
    private let slowInterval: TimeInterval = 10.0   // idle
    private let fastInterval: TimeInterval = 1.0    // active
    private let idleConfirmThreshold = 3            // fast-idle polls required
                                                    // before dropping back
    private var pollInterval: TimeInterval = 10.0
    private var idleConfirmCount = 0

    // Stats
    private var lastIn: UInt64 = 0
    private var lastOut: UInt64 = 0
    private var lastTickAt: Date = Date()
    private var currentLevel: Int = -1

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar only; no Dock icon.
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        Icons.warm()
        statusItem.button?.image = Icons.image(for: 0)
        currentLevel = 0

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Quit NetBar",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        statusItem.menu = menu

        // Prime the counters so the first delta isn't bogus.
        let stats = getNetworkStats()
        lastIn  = stats.bytesIn
        lastOut = stats.bytesOut
        lastTickAt = Date()

        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        // Use *actual* elapsed time so the rate stays correct when we hop
        // between slow and fast schedules (no off-by-20s artifact).
        let now = Date()
        let elapsed = max(0.001, now.timeIntervalSince(lastTickAt))
        lastTickAt = now

        let stats = getNetworkStats()
        let dIn  = stats.bytesIn  >= lastIn  ? stats.bytesIn  - lastIn  : 0
        let dOut = stats.bytesOut >= lastOut ? stats.bytesOut - lastOut : 0
        lastIn  = stats.bytesIn
        lastOut = stats.bytesOut

        let bytesPerSec = Double(dIn + dOut) / elapsed

        let newLevel: Int
        switch bytesPerSec {
        case ..<1_024:        newLevel = 0   //       < 1 KB/s
        case ..<102_400:      newLevel = 1   //     < 100 KB/s
        case ..<5_242_880:    newLevel = 2   //       < 5 MB/s
        default:              newLevel = 3   //      >= 5 MB/s
        }

        applyLevel(newLevel)
    }

    /// Hysteresis:
    ///   • Rising edge (newLevel > 0): render immediately, hop to fast polling.
    ///   • Falling edge to idle: require `idleConfirmThreshold` consecutive
    ///     idles before dropping the indicator and hopping back to slow polling.
    ///     One quiet second during a burst won't bounce us back to slow.
    private func applyLevel(_ newLevel: Int) {
        if newLevel > 0 {
            renderLevel(newLevel)
            idleConfirmCount = 0
            setInterval(fastInterval)
        } else {
            if currentLevel == 0 { return }    // already idle; stay on slow
            idleConfirmCount += 1
            if idleConfirmCount >= idleConfirmThreshold {
                renderLevel(0)
                setInterval(slowInterval)
            }
        }
    }

    private func setInterval(_ interval: TimeInterval) {
        guard pollInterval != interval else { return }
        pollInterval = interval
        scheduleTimer()
    }

    private func renderLevel(_ level: Int) {
        guard level != currentLevel else { return }
        currentLevel = level
        statusItem.button?.image = Icons.image(for: level)
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }
}

// MARK: - Entry

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()