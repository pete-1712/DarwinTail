import AppKit
import Darwin
import Foundation

/// Tier-2 macOS semantic bridge: apps, URLs, Raycast deeplinks, Apple Shortcuts, Spotlight, and AppleScript.
/// Always runs subprocesses with `SecretScrubber.sanitizedEnvironment()`.
public enum MacOSBridge {
    public static func openApp(_ name: String, bundleId: String? = nil, focusOnly: Bool = false) -> (ok: Bool, message: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBundle = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // Bundle-ID fast path: match running app first, else `open -b <bundleId>`.
        if !trimmedBundle.isEmpty {
            guard !trimmedBundle.hasPrefix("-"), !trimmedBundle.contains("\0") else {
                return (false, "Invalid bundle identifier.")
            }
            let lowerBundle = trimmedBundle.lowercased()
            if let running = NSWorkspace.shared.runningApplications.first(where: {
                ($0.bundleIdentifier?.lowercased() ?? "") == lowerBundle
            }) {
                running.activate(options: [.activateAllWindows])
                return (true, "Focused \(running.localizedName ?? trimmedBundle).")
            }
            if focusOnly {
                return (false, "App '\(trimmed.isEmpty ? trimmedBundle : trimmed)' is not running.")
            }
            let res = runProcess("/usr/bin/open", args: ["-b", trimmedBundle])
            if res.exitCode == 0 {
                return (true, "Opened \(trimmed.isEmpty ? trimmedBundle : trimmed).")
            }
            return (false, "Could not open bundle '\(trimmedBundle)': \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }

        guard !trimmed.isEmpty, !trimmed.hasPrefix("-"), !trimmed.contains("\0") else {
            return (false, "Invalid or empty app name.")
        }

        // Handle special macOS folder aliases locally (like "downloads", "desktop", "documents").
        let folderAliases: [String: FileManager.SearchPathDirectory] = [
            "downloads": .downloadsDirectory,
            "desktop": .desktopDirectory,
            "documents": .documentDirectory,
            "applications": .applicationDirectory,
        ]
        if let dir = folderAliases[trimmed.lowercased()],
           let url = FileManager.default.urls(for: dir, in: .userDomainMask).first {
            NSWorkspace.shared.open(url)
            return (true, "Opened \(trimmed).")
        }

        // Fast path: if already running, activate immediately without spawning `open`.
        let compactTarget = trimmed.lowercased().replacingOccurrences(of: " ", with: "")
        if let running = NSWorkspace.shared.runningApplications.first(where: {
            let n = ($0.localizedName?.lowercased() ?? "")
            return n == trimmed.lowercased() || n.replacingOccurrences(of: " ", with: "") == compactTarget
        }) {
            running.activate(options: [.activateAllWindows])
            return (true, "Focused \(running.localizedName ?? trimmed).")
        }

        if focusOnly {
            return (false, "App '\(trimmed)' is not running.")
        }

        // Common spoken two-word app aliases (e.g. "text edit" -> "TextEdit").
        let appAliases: [String: String] = [
            "textedit": "TextEdit",
            "systemsettings": "System Settings",
            "activitymonitor": "Activity Monitor",
            "appstore": "App Store",
            "voicememos": "Voice Memos",
            "quicktimeplayer": "QuickTime Player",
            "visualstudiocode": "Visual Studio Code",
            "vscode": "Visual Studio Code",
        ]
        let resolvedName = appAliases[compactTarget] ?? trimmed

        let res = runProcess("/usr/bin/open", args: ["-a", resolvedName])
        if res.exitCode == 0 {
            return (true, "Opened \(resolvedName).")
        }
        return (false, "Could not open app '\(trimmed)': \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
    }

    public static func focusApp(_ name: String) -> (ok: Bool, message: String) {
        let lower = name.lowercased()
        if let running = NSWorkspace.shared.runningApplications.first(where: {
            ($0.localizedName?.lowercased() ?? "") == lower ||
            ($0.localizedName?.lowercased().contains(lower) ?? false)
        }) {
            running.activate(options: [.activateAllWindows])
            return (true, "Focused \(running.localizedName ?? name).")
        }
        return openApp(name)
    }

    public static func openURL(_ raw: String) -> (ok: Bool, message: String) {
        var str = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !str.contains("://") {
            str = "https://" + str
        }
        guard let url = URL(string: str),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "raycast", "x-apple.systempreferences", "mailto"].contains(scheme) else {
            return (false, "Refused invalid or disallowed URL scheme: \(raw)")
        }
        let ok = NSWorkspace.shared.open(url)
        return (ok, ok ? "Opened \(str)." : "Failed to open \(str).")
    }

    public static func openRaycast(_ raw: String) -> (ok: Bool, message: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let urlStr: String
        if trimmed.hasPrefix("raycast://") {
            urlStr = trimmed
        } else {
            urlStr = "raycast://extensions/" + trimmed
        }
        return openURL(urlStr)
    }

    public static func runShortcut(name: String, input: String? = nil) -> (ok: Bool, message: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedName.hasPrefix("-"), !trimmedName.contains("\0") else {
            return (false, "Invalid shortcut name.")
        }
        var args = ["run", trimmedName]
        var tempFile: URL?
        if let input, !input.isEmpty {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("glide-sc-\(UUID().uuidString).txt")
            let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
            guard fd >= 0 else {
                return (false, "Failed to create secure temporary input file for shortcut.")
            }
            let data = Data(input.utf8)
            var writeOK = true
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                var writtenTotal = 0
                while writtenTotal < rawBuf.count {
                    let n = Darwin.write(fd, base.advanced(by: writtenTotal), rawBuf.count - writtenTotal)
                    if n < 0 {
                        if errno == EINTR { continue }
                        writeOK = false
                        break
                    }
                    if n == 0 {
                        writeOK = false
                        break
                    }
                    writtenTotal += n
                }
            }
            close(fd)
            guard writeOK else {
                unlink(tmp.path)
                return (false, "Failed to write temporary input file for shortcut.")
            }
            args.append(contentsOf: ["--input-path", tmp.path])
            tempFile = tmp
        }
        defer { if let tempFile { unlink(tempFile.path) } }
        let res = runProcess("/usr/bin/shortcuts", args: args)
        if res.exitCode == 0 {
            let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return (true, out.isEmpty ? "Ran shortcut '\(trimmedName)'." : out)
        }
        return (false, "Shortcut '\(trimmedName)' failed: \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
    }

    public static func listShortcuts() -> [String] {
        let res = runProcess("/usr/bin/shortcuts", args: ["list"])
        guard res.exitCode == 0 else { return [] }
        return res.stdout.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public static func spotlightSearch(query: String, limit: Int = 8) -> [String] {
        let safe = query.replacingOccurrences(of: "\"", with: "")
        let res = runProcess("/usr/bin/mdfind", args: ["-name", safe])
        guard res.exitCode == 0 else { return [] }
        return Array(res.stdout.split(separator: "\n").prefix(limit).map(String.init))
    }

    public static func runProcess(_ launchPath: String, args: [String], timeout: TimeInterval = 10) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = args
        proc.environment = SecretScrubber.sanitizedEnvironment()

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(timeout)
        while proc.isRunning && Date() < deadline {
            if Task.isCancelled {
                proc.terminate()
                return (-3, "", "Cancelled")
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        if proc.isRunning {
            proc.terminate()
            return (-2, "", "Timed out after \(Int(timeout))s")
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            proc.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
