import AppKit
import SwiftUI

@main
struct IconSwapApp: App {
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

    func applicationDidFinishLaunching(_: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "paintbrush.fill", accessibilityDescription: "IconSwap")
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.target = self
        }

        popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.contentViewController = NSHostingController(
            rootView: MainView(
                store: store,
                manager: manager,
                onPickerFlowChanged: { [weak self] isActive in
                    self?.isPickerFlowActive = isActive
                },
            ),
        )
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
        let item = NSMenuItem(
            title: "Quit IconSwap",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q",
        )
        menu.addItem(item)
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
