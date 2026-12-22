import Foundation

public struct TailscalePeerRelay: Codable, Sendable, Equatable {
    public var hostName: String
    public var dnsName: String?
    public var relay: String
    public var curAddr: String
    public var direct: Bool
    public var online: Bool

    public init(
        hostName: String,
        dnsName: String? = nil,
        relay: String,
        curAddr: String,
        direct: Bool,
        online: Bool
    ) {
        self.hostName = hostName
        self.dnsName = dnsName
        self.relay = relay
        self.curAddr = curAddr
        self.direct = direct
        self.online = online
    }
}

public struct TailscaleStatus: Codable, Sendable {
    public var installed: Bool
    public var cliPath: String?
    public var running: Bool
    public var backendState: String
    public var hostname: String?
    public var dnsName: String?
    public var tailnetIP: String?
    public var httpsURL: String?
    public var vncURL: String?
    public var peers: [TailscalePeerRelay]
    public var error: String?

    public init(
        installed: Bool,
        cliPath: String? = nil,
        running: Bool = false,
        backendState: String = "Unknown",
        hostname: String? = nil,
        dnsName: String? = nil,
        tailnetIP: String? = nil,
        httpsURL: String? = nil,
        vncURL: String? = nil,
        peers: [TailscalePeerRelay] = [],
        error: String? = nil
    ) {
        self.installed = installed
        self.cliPath = cliPath
        self.running = running
        self.backendState = backendState
        self.hostname = hostname
        self.dnsName = dnsName
        self.tailnetIP = tailnetIP
        self.httpsURL = httpsURL
        self.vncURL = vncURL
        self.peers = peers
        self.error = error
    }
}

/// Thin wrapper around the local `tailscale` CLI for MagicDNS discovery and `tailscale serve` HTTPS/WSS proxying.
public enum TailscaleHelper {
    private final class StatusCache: @unchecked Sendable {
        let lock = NSLock()
        var cachedStatus: TailscaleStatus?
        var lastFetch: Date = .distantPast
        var inFlight = false
    }

    private static let cache = StatusCache()

    public static func findCLI() -> String? {
        let candidates = [
            "/usr/local/bin/tailscale",
            "/opt/homebrew/bin/tailscale",
            "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Non-blocking cached Tailscale status lookup for hot HTTP/WebSocket paths.
    /// Triggers a background refresh on cold miss or when `ttl` expires.
    public static func statusCached(ttl: TimeInterval = 30.0) -> TailscaleStatus {
        let now = Date()
        let (snapshot, shouldRefresh): (TailscaleStatus?, Bool) = cache.lock.withLock {
            let stale = cache.cachedStatus == nil || now.timeIntervalSince(cache.lastFetch) >= ttl
            if stale && !cache.inFlight {
                cache.inFlight = true
                return (cache.cachedStatus, true)
            }
            return (cache.cachedStatus, false)
        }
        if shouldRefresh {
            DispatchQueue.global(qos: .utility).async {
                let fresh = status()
                cache.lock.withLock {
                    cache.cachedStatus = fresh
                    cache.lastFetch = Date()
                    cache.inFlight = false
                }
            }
        }
        if let snapshot {
            return snapshot
        }
        return TailscaleStatus(installed: findCLI() != nil, running: false, backendState: "Checking")
    }

    public static func status(httpsPort: Int = 443) -> TailscaleStatus {
        guard let cli = findCLI() else {
            return TailscaleStatus(installed: false, backendState: "NotInstalled", error: "Tailscale CLI not found.")
        }
        let res = run(cli: cli, args: ["status", "--json"])
        guard res.exitCode == 0, let data = res.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let msg = res.stderr.isEmpty ? "Tailscale daemon is not running or unreachable." : res.stderr
            return TailscaleStatus(installed: true, cliPath: cli, running: false, backendState: "Stopped", error: msg)
        }
        let state = (json["BackendState"] as? String) ?? "Unknown"
        let selfNode = json["Self"] as? [String: Any]
        let rawHost = selfNode?["HostName"] as? String
        let host = (rawHost?.isEmpty == false) ? rawHost : nil
        let rawDNS = selfNode?["DNSName"] as? String
        let trimmedDNS = rawDNS?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let dns = (trimmedDNS?.isEmpty == false) ? trimmedDNS : nil
        let ips = (selfNode?["TailscaleIPs"] as? [String]) ?? []
        let ipv4 = ips.first { $0.contains(".") } ?? ips.first
        let running = state == "Running"
        var httpsURL: String? = nil
        var vncURL: String? = nil
        if let dns, !dns.isEmpty {
            httpsURL = httpsPort == 443 ? "https://\(dns)" : "https://\(dns):\(httpsPort)"
            vncURL = "vnc://\(dns)"
        } else if let ipv4 {
            vncURL = "vnc://\(ipv4)"
        }
        var peers: [TailscalePeerRelay] = []
        if let peerMap = json["Peer"] as? [String: [String: Any]] {
            for (_, p) in peerMap {
                let pHost = (p["HostName"] as? String) ?? "peer"
                let rawPDNS = p["DNSName"] as? String
                let pDNS = rawPDNS?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                let relay = (p["Relay"] as? String) ?? ""
                let curAddr = (p["CurAddr"] as? String) ?? ""
                let online = (p["Online"] as? Bool) ?? false
                peers.append(TailscalePeerRelay(
                    hostName: pHost,
                    dnsName: (pDNS?.isEmpty == false) ? pDNS : nil,
                    relay: relay,
                    curAddr: curAddr,
                    direct: !curAddr.isEmpty,
                    online: online
                ))
            }
            peers.sort { ($0.online ? 0 : 1, $0.hostName) < ($1.online ? 0 : 1, $1.hostName) }
        }
        return TailscaleStatus(
            installed: true,
            cliPath: cli,
            running: running,
            backendState: state,
            hostname: host,
            dnsName: dns,
            tailnetIP: ipv4,
            httpsURL: httpsURL,
            vncURL: vncURL,
            peers: peers
        )
    }

    public static func enableServe(localPort: Int, httpsPort: Int = 443) -> (ok: Bool, output: String) {
        guard let cli = findCLI() else { return (false, "Tailscale CLI not found.") }
        let res = run(cli: cli, args: ["serve", "--bg", "--https=\(httpsPort)", "http://127.0.0.1:\(localPort)"])
        let out = [res.stdout, res.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        return (res.exitCode == 0, out.isEmpty ? (res.exitCode == 0 ? "Tailscale Serve enabled." : "Failed to enable Tailscale Serve.") : out)
    }

    public static func disableServe(httpsPort: Int = 443) -> (ok: Bool, output: String) {
        guard let cli = findCLI() else { return (false, "Tailscale CLI not found.") }
        let res = run(cli: cli, args: ["serve", "--https=\(httpsPort)", "off"])
        let out = [res.stdout, res.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        return (res.exitCode == 0, out.isEmpty ? (res.exitCode == 0 ? "Tailscale Serve disabled." : "Failed to disable Tailscale Serve.") : out)
    }

    private static func run(cli: String, args: [String], timeout: TimeInterval = 2.0) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: cli)
        proc.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let exited = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in exited.signal() }

        do {
            try proc.run()
        } catch {
            return (1, "", error.localizedDescription)
        }

        final class PipeBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = PipeBox()
        let errBox = PipeBox()
        let drainGroup = DispatchGroup()

        drainGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            drainGroup.leave()
        }
        drainGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            drainGroup.leave()
        }

        if exited.wait(timeout: .now() + timeout) == .timedOut {
            if proc.isRunning {
                proc.terminate()
                if exited.wait(timeout: .now() + 0.2) == .timedOut && proc.isRunning {
                    kill(proc.processIdentifier, SIGKILL)
                }
            }
            _ = drainGroup.wait(timeout: .now() + 0.2)
            return (124, "", "tailscale command timed out after \(Int(timeout))s.")
        }

        _ = drainGroup.wait(timeout: .now() + 0.3)
        let out = String(data: outBox.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let err = String(data: errBox.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (proc.terminationStatus, out, err)
    }
}
