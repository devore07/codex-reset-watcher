import AppKit
import IOKit
import IOKit.ps

private let names = [
    "cpu": "CPU", "ram": "Memory", "gpu": "GPU", "net": "Network", "battery": "Battery",
    "claude5": "Claude 5h", "claude7": "Claude 7d", "codex7": "GPT 7d",
]
private let watcher = "/Applications/Codex Reset Watcher.app"
private struct Reading: Decodable {
    let remaining: Int?
    let reset: TimeInterval?
    let stale, blocked, noLimit: Bool
}
private func readWatcher() -> [String: Reading]? {
    let name = "com.devore07.watcher.usage.v1.\(getuid())" as CFString
    guard let port = CFMessagePortCreateRemote(nil, name) else { return nil }
    var reply: Unmanaged<CFData>?
    guard CFMessagePortSendRequest(port, 1, nil, 0.2, 0.4, CFRunLoopMode.defaultMode.rawValue, &reply) == 0,
        let data = reply?.takeRetainedValue() as Data?, data.count < 2048
    else { return nil }
    return try? JSONDecoder().decode([String: Reading].self, from: data)
}
private struct Tile: Equatable {
    let value, detail: String
    var bar: Int? = nil
    var tint = "#93F5DC"
    init(_ value: String, _ detail: String, _ bar: Int? = nil, _ tint: String = "#93F5DC") {
        self.value = value
        self.detail = detail
        self.bar = bar
        self.tint = tint
    }
    static func usage(_ r: Reading?, now: TimeInterval) -> Self {
        guard let r else { return Tile("—", "Open app") }
        if r.noLimit { return Tile("∞", r.stale ? "Last seen" : "No cap") }
        if let date = r.reset, date <= now { return Tile("—", "Updating") }
        guard let n = r.remaining, (0...100).contains(n) else { return Tile("—", r.blocked ? "Blocked" : "No data") }
        let color = (r.blocked || n < 25) ? "#FF8E88" : n < 60 ? "#FFCD79" : "#93F5DC"
        var timing = "Left"
        if let date = r.reset, date.isFinite, date < 4_102_444_800 {
            let minutes = max(1, Int(ceil((date - now) / 60)))
            timing =
                minutes >= 1440 ? "\(minutes/1440)d \(minutes/60%24)h" : minutes >= 60 ? "\(minutes/60)h \(minutes%60)m" : "\(minutes)m"
        }
        let detail = r.stale ? (r.blocked ? "Was blocked" : "Last seen") : r.blocked ? "Blocked" : timing
        return Tile("\(n)%" + (r.stale ? "*" : ""), detail, n, r.stale ? "#D3D5DF" : color)
    }
    func image(_ id: String) -> String {
        let shade = id.hasPrefix("claude") ? "#45291F" : id == "codex7" ? "#172F52" : "#112F36"
        let size = value.count > 4 ? 42 : 49
        let width = min(116, max(0, Double(bar ?? 0) * 1.16))
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="144" height="144" viewBox="0 0 144 144">
            <rect width="144" height="144" fill="\(shade)"/>
            <g text-anchor="middle" font-family="Helvetica Neue,Arial,sans-serif" font-weight="bold" fill="white">
            <text x="72" y="31" font-size="23">\(names[id] ?? "")</text>
            <text x="72" y="83" font-size="\(size)" fill="\(tint)">\(value)</text>
            <rect x="14" y="94" width="116" height="6" rx="3" fill="#FFFFFF" opacity=".18"/>
            <rect x="14" y="94" width="\(width)" height="6" rx="3" fill="\(tint)"/>
            <text x="72" y="129" font-size="\(detail.count > 9 ? 18 : 21)">\(detail)</text></g></svg>
            """
        return "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
    }
}

private struct Hardware {
    var previousCPU: (busy: UInt32, idle: UInt32)?
    var previousNetwork: (rx: UInt64, tx: UInt64, at: Double)?
    mutating func sample() -> [String: Tile] {
        var tiles = [String: Tile]()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var cpu = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: cpu) / 4)
        if withUnsafeMutablePointer(
            to: &cpu,
            { p in
                p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
                }
            }) == KERN_SUCCESS
        {
            let ticks = cpu.cpu_ticks
            let busy = ticks.0 &+ ticks.1 &+ ticks.3
            if let old = previousCPU {
                let used = Double(busy &- old.busy)
                let total = used + Double(ticks.2 &- old.idle)
                if total > 0 {
                    let n = Int((used / total * 100).rounded())
                    tiles["cpu"] = Tile("\(n)%", "Load", n)
                }
            } else {
                tiles["cpu"] = Tile("…", "Sampling")
            }
            previousCPU = (busy, ticks.2)
        }
        var vm = vm_statistics64_data_t()
        count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / 4)
        if withUnsafeMutablePointer(
            to: &vm,
            { p in
                p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    host_statistics64(host, HOST_VM_INFO64, $0, &count)
                }
            }) == KERN_SUCCESS
        {
            let pages = max(0, Int(vm.internal_page_count) - Int(vm.purgeable_count)) + Int(vm.wire_count) + Int(vm.compressor_page_count)
            let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
            let used = Double(pages) * Double(getpagesize()) / 1_073_741_824
            tiles["ram"] = Tile(String(format: "%.1f", used), "of \(Int(total)) GB", Int(100 * used / total))
        }
        let gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        if gpu != 0 {
            defer { IOObjectRelease(gpu) }
            if let stats = IORegistryEntryCreateCFProperty(gpu, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
                let n = stats["Device Utilization %"] as? Int, (0...100).contains(n)
            {
                tiles["gpu"] = Tile("\(n)%", "Load", n)
            }
        }
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        {
            for item in list {
                guard let source = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                    source["Type"] as? String == "InternalBattery", let n = source["Current Capacity"] as? Int,
                    let max = source["Max Capacity"] as? Int, max > 0
                else { continue }
                let pct = 100 * n / max
                let label =
                    source["Is Charging"] as? Bool == true
                    ? "Charging" : source["Power Source State"] as? String == "AC Power" ? "AC power" : "Battery"
                tiles["battery"] = Tile("\(pct)%", label, pct, pct < 20 ? "#FF8E88" : "#93F5DC")
            }
        }
        var first: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&first) == 0, let first {
            defer { freeifaddrs(first) }
            var rx: UInt64 = 0
            var tx: UInt64 = 0
            for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
                let ifa = p.pointee
                guard ifa.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString: ifa.ifa_name).hasPrefix("en"),
                    ifa.ifa_flags & UInt32(IFF_UP) != 0, let data = ifa.ifa_data?.assumingMemoryBound(to: if_data.self)
                else { continue }
                rx += UInt64(data.pointee.ifi_ibytes)
                tx += UInt64(data.pointee.ifi_obytes)
            }
            let t = ProcessInfo.processInfo.systemUptime
            if let old = previousNetwork, t > old.at, rx >= old.rx, tx >= old.tx {
                let down = Double(rx - old.rx) / (t - old.at) / 1e6
                let up = Double(tx - old.tx) / (t - old.at) / 1e6
                tiles["net"] = Tile(String(format: down >= 100 ? "%.0f" : "%.1f", down), String(format: "↑%.1f MB/s", up))
            } else {
                tiles["net"] = Tile("…", "MB/s")
            }
            previousNetwork = (rx, tx, t)
        }
        return tiles
    }
}

@main @MainActor private final class WatcherKeys {
    let socket: URLSessionWebSocketTask
    var keys = [String: String](), sent = [String: Tile]()
    var hardware = Hardware()
    var updater: Task<Void, Never>?
    init(_ url: URL) {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        socket = URLSession(configuration: config).webSocketTask(with: url)
    }
    func send(_ object: [String: Any]) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
    func update() async throws {
        var values = hardware.sample()
        let usage = readWatcher()
        for id in ["claude5", "claude7", "codex7"] {
            values[id] = .usage(usage?[id], now: Date().timeIntervalSince1970)
        }
        for (ctx, id) in keys {
            let tile = values[id] ?? Tile("—", "No data")
            guard sent[ctx] != tile, keys[ctx] == id else { continue }
            sent[ctx] = tile
            try await send(["event": "setImage", "context": ctx, "payload": ["target": 0, "image": tile.image(id)]])
        }
    }
    func handle(_ data: Data) {
        guard let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let event = msg["event"] as? String, let ctx = msg["context"] as? String
        else { return }
        switch event {
        case "willAppear":
            guard let action = msg["action"] as? String, let id = action.split(separator: ".").last.map(String.init),
                action == "com.devore07.watcher." + id, names[id] != nil
            else { return }
            keys[ctx] = id
            sent[ctx] = nil
            if updater == nil {
                updater = Task {
                    do {
                        try await Task.sleep(for: .milliseconds(120))
                        while !Task.isCancelled {
                            try await update()
                            try await Task.sleep(for: .seconds(3))
                        }
                    } catch { if !Task.isCancelled { socket.cancel(with: .goingAway, reason: nil) } }
                }
            }
        case "willDisappear":
            keys[ctx] = nil
            sent[ctx] = nil
            if keys.isEmpty {
                updater?.cancel()
                updater = nil
                hardware = Hardware()
            }
        case "keyDown":
            guard let id = keys[ctx] else { return }
            let path = ["claude5", "claude7", "codex7"].contains(id) ? watcher : "/System/Applications/Utilities/Activity Monitor.app"
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        default: break
        }
    }
    static func main() async {
        let args = CommandLine.arguments
        if args.contains("--check") || args.contains("--live") {
            var hw = Hardware()
            _ = hw.sample()
            try? await Task.sleep(for: .seconds(1))
            let tiles = hw.sample()
            for id in ["cpu", "ram", "gpu", "net", "battery"] {
                print(id, tiles[id]?.value ?? "unavailable", tiles[id]?.detail ?? "")
            }
            let now = Date().timeIntervalSince1970
            precondition(Tile.usage(nil, now: now).value == "—")
            precondition(
                Tile.usage(Reading(remaining: 12, reset: now, stale: false, blocked: false, noLimit: false), now: now).value == "—")
            precondition(
                Tile.usage(Reading(remaining: 0, reset: nil, stale: false, blocked: true, noLimit: false), now: now).detail == "Blocked")
            if args.contains("--live") {
                guard let reply = readWatcher() else {
                    print("Watcher unavailable")
                    exit(2)
                }
                for id in ["claude5", "claude7", "codex7"] {
                    let tile = Tile.usage(reply[id], now: now)
                    print(id, tile.value, tile.detail)
                }
            }
            return
        }
        func arg(_ key: String) -> String? {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard let raw = arg("-port"), let port = UInt16(raw), port > 0, let uuid = arg("-pluginUUID"),
            arg("-registerEvent") == "registerPlugin", let url = URL(string: "ws://127.0.0.1:\(port)")
        else { exit(1) }
        let plugin = WatcherKeys(url)
        plugin.socket.resume()
        do {
            try await plugin.send(["event": "registerPlugin", "uuid": uuid])
            while true {
                switch try await plugin.socket.receive() {
                case .string(let text): plugin.handle(Data(text.utf8))
                case .data(let data): plugin.handle(data)
                @unknown default: break
                }
            }
        } catch { plugin.updater?.cancel() }
    }
}
