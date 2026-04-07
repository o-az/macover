import AppKit
import SwiftUI

@main
struct MacoverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let store = MappingStore()
    private let manager = IconManager()
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var isPickerFlowActive = false
    private let iconGalleryURL = URL(string: "https://macosicons.com")!

    func applicationDidFinishLaunching(_: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "paintbrush.fill", accessibilityDescription: "Macover")
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.target = self
        }

        popover = NSPopover()
        popover.behavior = .applicationDefined

        let hostingController = NSHostingController(
            rootView: MainView(
                store: store,
                manager: manager,
                onPickerFlowChanged: { [weak self] isActive in
                    self?.isPickerFlowActive = isActive
                },
            ),
        )
        // Make the hosting view transparent so the VisualEffectBackground shows through
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = .clear
        popover.contentViewController = hostingController
    }

    func applicationWillTerminate(_: Notification) {
        removeClickMonitors()
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }

        if event.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            closePopover()
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
            installClickMonitors()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let sourceCodeItem = NSMenuItem(
            title: "Source Code",
            action: #selector(openSourceCode),
            keyEquivalent: "",
        )
        sourceCodeItem.target = self
        sourceCodeItem.isEnabled = sourceCodeURL() != nil
        menu.addItem(sourceCodeItem)

        let findIconsItem = NSMenuItem(
            title: "Find Icons",
            action: #selector(openIconGallery),
            keyEquivalent: "",
        )
        findIconsItem.target = self
        menu.addItem(findIconsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit \(displayName)",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q",
        )
        quitItem.keyEquivalentModifierMask = [.command]
        menu.addItem(quitItem)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil // reset so left-click works again
    }

    func applicationDidResignActive(_: Notification) {
        guard popover.isShown, !isPickerFlowActive else { return }
        closePopover()
    }

    private func closePopover() {
        popover.performClose(nil)
        removeClickMonitors()
    }

    private func installClickMonitors() {
        removeClickMonitors()

        localClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown],
        ) { [weak self] event in
            self?.handleClick(at: NSEvent.mouseLocation)
            return event
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown],
        ) { [weak self] _ in
            self?.handleClick(at: NSEvent.mouseLocation)
        }
    }

    private func removeClickMonitors() {
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    private func handleClick(at screenPoint: NSPoint) {
        guard popover.isShown, !isPickerFlowActive else { return }
        guard !isPointInsidePopover(screenPoint), !isPointInsideStatusButton(screenPoint) else { return }
        closePopover()
    }

    private var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
            Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ??
            "Macover"
    }

    @objc private func openSourceCode() {
        guard let url = sourceCodeURL() else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openIconGallery() {
        NSWorkspace.shared.open(iconGalleryURL)
    }

    private func sourceCodeURL() -> URL? {
        if let remote = gitRemoteURLString(), let remoteURL = normalizedRemoteURL(from: remote) {
            return remoteURL
        }

        return repositoryRootURL()
    }

    private func repositoryRootURL() -> URL? {
        var candidateURL = Bundle.main.bundleURL.deletingLastPathComponent()

        for _ in 0 ..< 5 {
            if FileManager.default.fileExists(atPath: candidateURL.appendingPathComponent(".git").path) {
                return candidateURL
            }
            candidateURL.deleteLastPathComponent()
        }

        return nil
    }

    private func gitRemoteURLString() -> String? {
        guard let repoRootURL = repositoryRootURL() else { return nil }

        let process = Process()
        process.currentDirectoryURL = repoRootURL
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["config", "--get", "remote.origin.url"]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }

        guard process.terminationStatus == 0 else { return nil }

        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let remote = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return remote?.isEmpty == false ? remote : nil
    }

    private func normalizedRemoteURL(from remote: String) -> URL? {
        if remote.hasPrefix("git@github.com:") {
            let path = remote
                .replacingOccurrences(of: "git@github.com:", with: "")
                .replacingOccurrences(of: ".git", with: "")
            return URL(string: "https://github.com/\(path)")
        }

        if remote.hasPrefix("https://github.com/") || remote.hasPrefix("http://github.com/") {
            let sanitizedRemote = remote.replacingOccurrences(of: ".git", with: "")
            return URL(string: sanitizedRemote)
        }

        return nil
    }

    private func isPointInsidePopover(_ screenPoint: NSPoint) -> Bool {
        guard let window = popover.contentViewController?.view.window else { return false }
        return window.frame.contains(screenPoint)
    }

    private func isPointInsideStatusButton(_ screenPoint: NSPoint) -> Bool {
        guard
            let button = statusItem.button,
            let window = button.window
        else {
            return false
        }

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = window.convertToScreen(buttonRectInWindow)
        return buttonRectOnScreen.contains(screenPoint)
    }
}
