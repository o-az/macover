import AppKit
import Foundation

@MainActor
class IconManager: ObservableObject {
    @Published var status: (message: String, isError: Bool)?

    private var watchers: [UUID: DispatchSourceFileSystemObject] = [:]
    private var debounceTimers: [UUID: Timer] = [:]
    private let temporaryAccessACL =
        "\(NSUserName()) allow list,search,readattr,writeattr,readextattr," +
        "writeextattr,readsecurity,add_file,add_subdirectory,delete_child,delete"

    // MARK: - Icon Operations

    func applyIcon(for mapping: IconMapping) {
        guard FileManager.default.fileExists(atPath: mapping.icnsPath) else {
            setStatus("Icon file not found: \(URL(fileURLWithPath: mapping.icnsPath).lastPathComponent)", isError: true)
            return
        }
        guard NSImage(contentsOfFile: mapping.icnsPath) != nil else {
            setStatus("Failed to load icon file", isError: true)
            return
        }

        guard let image = NSImage(contentsOfFile: mapping.icnsPath) else {
            setStatus("Failed to decode icon file", isError: true)
            return
        }

        if setIcon(image, for: mapping.appPath) {
            refreshDock()
            setStatus("Applied icon for \(mapping.appName)", isError: false)
            return
        }

        setStatus("Failed to apply icon for \(mapping.appName)", isError: true)
    }

    @discardableResult
    func revertIcon(for mapping: IconMapping) -> Bool {
        if setIcon(nil, for: mapping.appPath) {
            refreshDock()
            setStatus("Reverted \(mapping.appName)", isError: false)
            return true
        }

        setStatus("Failed to revert \(mapping.appName)", isError: true)
        return false
    }

    func revertAll(_ mappings: [IconMapping]) -> Set<UUID> {
        guard !mappings.isEmpty else { return [] }

        var revertedIDs = Set<UUID>()
        var pendingElevated: [IconMapping] = []
        var failures: [String] = []

        for mapping in mappings {
            if NSWorkspace.shared.setIcon(nil, forFile: mapping.appPath, options: []) {
                revertedIDs.insert(mapping.id)
            } else {
                pendingElevated.append(mapping)
            }
        }

        if !pendingElevated.isEmpty {
            let elevatedPaths = pendingElevated.map(\.appPath)
            guard grantTemporaryWriteAccess(to: elevatedPaths) else {
                return revertedIDs
            }
            defer { revokeTemporaryWriteAccess(from: elevatedPaths) }

            for mapping in pendingElevated {
                if NSWorkspace.shared.setIcon(nil, forFile: mapping.appPath, options: []) {
                    revertedIDs.insert(mapping.id)
                } else {
                    failures.append("\(mapping.appName): reset failed")
                }
            }
        }

        if !revertedIDs.isEmpty {
            refreshDock()
        }

        if failures.isEmpty {
            setStatus("Reset all mapped apps to default", isError: false)
        } else if !revertedIDs.isEmpty {
            setStatus("Reset \(revertedIDs.count) app(s); \(failures.joined(separator: " | "))", isError: true)
        } else {
            setStatus(failures.joined(separator: " | "), isError: true)
        }

        return revertedIDs
    }

    func applyAll(_ mappings: [IconMapping]) {
        guard !mappings.isEmpty else { return }

        var directSuccessCount = 0
        var pendingElevated: [(mapping: IconMapping, image: NSImage)] = []
        var failures: [String] = []

        for mapping in mappings {
            guard let image = loadIconImage(for: mapping, failures: &failures) else {
                continue
            }

            if NSWorkspace.shared.setIcon(image, forFile: mapping.appPath, options: []) {
                directSuccessCount += 1
            } else {
                pendingElevated.append((mapping, image))
            }
        }

        if !pendingElevated.isEmpty {
            let elevatedPaths = pendingElevated.map(\.mapping.appPath)
            guard grantTemporaryWriteAccess(to: elevatedPaths) else {
                return
            }
            defer { revokeTemporaryWriteAccess(from: elevatedPaths) }

            for item in pendingElevated {
                if NSWorkspace.shared.setIcon(item.image, forFile: item.mapping.appPath, options: []) {
                    directSuccessCount += 1
                } else {
                    failures.append("\(item.mapping.appName): permission workaround still failed")
                }
            }
        }

        reportApplyAllResult(successCount: directSuccessCount, failures: failures)
    }

    func clearIconCache() {
        let script = """
        #!/bin/bash
        rm -rf /Library/Caches/com.apple.iconservices.store 2>/dev/null
        find /private/var/folders/ -name com.apple.iconservices -exec rm -rf {} + 2>/dev/null
        find /private/var/folders/ -name com.apple.dock.iconcache -exec rm -rf {} + 2>/dev/null
        killall Dock 2>/dev/null
        exit 0
        """
        if runPrivilegedScript(script) {
            setStatus("Icon cache cleared & Dock restarted", isError: false)
        }
    }

    func showStatus(_ message: String, isError: Bool) {
        setStatus(message, isError: isError)
    }

    // MARK: - File Watching

    func startWatching(_ mappings: [IconMapping], onChanged: @escaping @Sendable (IconMapping) -> Void) {
        stopAllWatching()
        for mapping in mappings {
            let fileDescriptor = open(mapping.appPath, O_EVTONLY)
            guard fileDescriptor >= 0 else { continue }

            let src = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fileDescriptor,
                eventMask: [.write, .rename, .attrib],
                queue: .main,
            )
            let mid = mapping.id
            src.setEventHandler { [weak self] in
                self?.debounceTimers[mid]?.invalidate()
                self?.debounceTimers[mid] = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in
                    onChanged(mapping)
                }
            }
            src.setCancelHandler { close(fileDescriptor) }
            src.resume()
            watchers[mapping.id] = src
        }
    }

    func stopAllWatching() {
        watchers.values.forEach { $0.cancel() }
        debounceTimers.values.forEach { $0.invalidate() }
        watchers.removeAll()
        debounceTimers.removeAll()
    }

    // MARK: - Private Helpers

    private func setIcon(_ image: NSImage?, for appPath: String) -> Bool {
        if NSWorkspace.shared.setIcon(image, forFile: appPath, options: []) {
            return true
        }

        guard grantTemporaryWriteAccess(to: [appPath]) else {
            return false
        }
        defer { revokeTemporaryWriteAccess(from: [appPath]) }

        return NSWorkspace.shared.setIcon(image, forFile: appPath, options: [])
    }

    private func grantTemporaryWriteAccess(to appPaths: [String]) -> Bool {
        guard !appPaths.isEmpty else { return true }

        var lines = ["#!/bin/bash", "set -e", "ACL='\(esc(temporaryAccessACL))'"]
        for path in appPaths {
            lines.append("/bin/chmod -a \"$ACL\" '\(esc(path))' 2>/dev/null || true")
            lines.append("/bin/chmod +a \"$ACL\" '\(esc(path))'")
        }
        return runPrivilegedScript(lines.joined(separator: "\n"))
    }

    private func revokeTemporaryWriteAccess(from appPaths: [String]) {
        guard !appPaths.isEmpty else { return }

        var lines = ["#!/bin/bash", "ACL='\(esc(temporaryAccessACL))'"]
        for path in appPaths {
            lines.append("/bin/chmod -a \"$ACL\" '\(esc(path))' 2>/dev/null || true")
        }
        _ = runPrivilegedScript(lines.joined(separator: "\n"), reportErrors: false)
    }

    private func esc(_ text: String) -> String {
        text.replacingOccurrences(of: "'", with: "'\\''")
    }

    private func refreshDock() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        proc.arguments = ["Dock"]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
    }

    private func setStatus(_ message: String, isError: Bool) {
        status = (message, isError)
    }

    private func runPrivilegedScript(_ script: String, reportErrors: Bool = true) -> Bool {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("iconswap-\(UUID().uuidString).sh")

        do {
            try script.write(to: tmp, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmp.path)
        } catch {
            if reportErrors {
                setStatus("Failed to prepare script: \(error)", isError: true)
            }
            return false
        }

        defer { try? FileManager.default.removeItem(at: tmp) }

        let appleScript = "do shell script \"/bin/bash '\(tmp.path)'\" with administrator privileges"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", appleScript]

        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()

        do {
            try proc.run()
            proc.waitUntilExit()

            if proc.terminationStatus != 0 {
                guard reportErrors else { return false }
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let errStr = String(data: errData, encoding: .utf8) ?? "Unknown error"
                if errStr.contains("-128") || errStr.lowercased().contains("cancel") {
                    setStatus("Authentication cancelled", isError: true)
                } else {
                    setStatus(errStr.trimmingCharacters(in: .whitespacesAndNewlines), isError: true)
                }
                return false
            }
            return true
        } catch {
            if reportErrors {
                setStatus("Failed to run privileged command: \(error)", isError: true)
            }
            return false
        }
    }
}

private extension IconManager {
    func loadIconImage(for mapping: IconMapping, failures: inout [String]) -> NSImage? {
        guard FileManager.default.fileExists(atPath: mapping.icnsPath) else {
            failures.append("\(mapping.appName): icon file missing")
            return nil
        }

        guard let image = NSImage(contentsOfFile: mapping.icnsPath) else {
            failures.append("\(mapping.appName): invalid icon file")
            return nil
        }

        return image
    }

    func reportApplyAllResult(successCount: Int, failures: [String]) {
        if successCount > 0 {
            refreshDock()
        }

        if failures.isEmpty {
            setStatus("Applied all icons", isError: false)
        } else if successCount > 0 {
            let message = "Applied \(successCount) icon(s); \(failures.joined(separator: " | "))"
            setStatus(message, isError: true)
        } else {
            setStatus(failures.joined(separator: " | "), isError: true)
        }
    }
}
