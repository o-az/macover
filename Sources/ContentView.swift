import AppKit
import Foundation
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    init(material: NSVisualEffectView.Material = .hudWindow, blendingMode: NSVisualEffectView.BlendingMode = .behindWindow) {
        self.material = material
        self.blendingMode = blendingMode
    }

    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context _: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct MainView: View {
    @ObservedObject var store: MappingStore
    @ObservedObject var manager: IconManager
    @AppStorage("autoReapply") private var autoReapply = false
    @StateObject private var launchAtLogin = LaunchAtLoginController()
    @State private var isDropTargeted = false
    @State private var pendingDroppedAppURL: URL?
    @State private var pendingDroppedIconURL: URL?
    let onPickerFlowChanged: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                Image(systemName: "paintbrush.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                Text("Macover")
                    .font(.title3.bold())
                Spacer()
            }

            Divider()

            // Mappings list
            if store.mappings.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "app.badge.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("No icon mappings yet")
                        .foregroundColor(.secondary)
                    Text("Click + or drop an app and .icns file")
                        .font(.caption)
                        .foregroundColor(.secondary.opacity(0.7))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.mappings) { mapping in
                            MappingRow(mapping: mapping, store: store, manager: manager)
                        }
                    }
                }
                .frame(maxHeight: 250)
            }

            Divider()

            // Actions
            HStack(spacing: 8) {
                Button(action: addMapping, label: {
                    Label("Add", systemImage: "plus")
                })
                Button(action: applyAllIcons, label: {
                    Label("Apply All", systemImage: "arrow.clockwise")
                })
                .disabled(store.mappings.isEmpty)
                Button(action: resetAllToDefault, label: {
                    Label("Reset All", systemImage: "arrow.uturn.backward")
                })
                .disabled(store.mappings.isEmpty)
                Button(action: clearIconCache, label: {
                    Label("Clear Cache", systemImage: "xmark.bin")
                })
                Spacer()
            }

            // Toggles
            Toggle("Auto re-apply when apps update", isOn: $autoReapply)
                .toggleStyle(.checkbox)
                .onChange(of: autoReapply) { _, newValue in
                    if newValue { startWatching() } else { manager.stopAllWatching() }
                }

            Toggle("Start on launch", isOn: startOnLaunchBinding)
                .toggleStyle(.checkbox)

            // Status
            if let status = manager.status {
                HStack(spacing: 4) {
                    Image(systemName: status.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    Text(status.message)
                        .lineLimit(2)
                }
                .font(.caption)
                .foregroundColor(status.isError ? .orange : .green)
            }
        }
        .padding(16)
        .frame(width: 380)
        .background(VisualEffectBackground())
        .overlay(dropTargetOverlay)
        .onAppear {
            if autoReapply { startWatching() }
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted, perform: handleDrop)
    }

    // MARK: - Actions

    private var startOnLaunchBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isEnabled },
            set: { newValue in
                toggleStartOnLaunch(newValue)
            },
        )
    }

    private var dropTargetOverlay: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(
                isDropTargeted ? Color.accentColor : Color.clear,
                style: StrokeStyle(lineWidth: 2, dash: [6, 6]),
            )
    }

    private func addMapping() {
        NSApp.activate(ignoringOtherApps: true)
        onPickerFlowChanged(true)
        defer { onPickerFlowChanged(false) }

        // Step 1: Pick application
        let appPanel = NSOpenPanel()
        appPanel.title = "Select Application"
        appPanel.message = "Choose the app whose icon you want to change"
        appPanel.allowedContentTypes = [.applicationBundle]
        appPanel.directoryURL = URL(fileURLWithPath: "/Applications")
        appPanel.allowsMultipleSelection = false
        guard appPanel.runModal() == .OK, let appURL = appPanel.url else { return }

        // Step 2: Pick .icns file
        let iconPanel = NSOpenPanel()
        iconPanel.title = "Select Icon File (.icns)"
        iconPanel.message = "Choose the replacement icon"
        iconPanel.allowedContentTypes = [UTType("com.apple.icns")!]
        iconPanel.allowsMultipleSelection = false
        guard iconPanel.runModal() == .OK, let iconURL = iconPanel.url else { return }

        addMapping(appURL: appURL, iconURL: iconURL)
    }

    private func addMapping(appURL: URL, iconURL: URL) {
        guard appURL.pathExtension == "app" else {
            manager.showStatus("Drop an application bundle (.app)", isError: true)
            return
        }
        guard iconURL.pathExtension.lowercased() == "icns" else {
            manager.showStatus("Drop a macOS icon file (.icns)", isError: true)
            return
        }

        // Detect the app's CFBundleIconFile
        var iconName = "AppIcon.icns"
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        if let plist = NSDictionary(contentsOf: plistURL),
           let name = plist["CFBundleIconFile"] as? String {
            iconName = name.hasSuffix(".icns") ? name : name + ".icns"
        }

        store.add(IconMapping(
            appPath: appURL.path,
            icnsPath: iconURL.path,
            originalIconName: iconName,
        ))
    }

    private func startWatching() {
        manager.startWatching(store.mappings) { mapping in
            Task { @MainActor in
                manager.applyIcon(for: mapping)
            }
        }
    }

    private func applyAllIcons() {
        manager.applyAll(store.mappings)
    }

    private func clearIconCache() {
        manager.clearIconCache()
    }

    private func resetAllToDefault() {
        let revertedIDs = manager.revertAll(store.mappings)
        guard !revertedIDs.isEmpty else { return }

        manager.stopAllWatching()
        store.remove(ids: revertedIDs)

        if autoReapply, !store.mappings.isEmpty {
            startWatching()
        }
    }

    private func toggleStartOnLaunch(_ enabled: Bool) {
        do {
            let status = try launchAtLogin.setEnabled(enabled)
            switch status {
            case .enabled:
                manager.showStatus("Start on launch enabled", isError: false)
            case .notRegistered:
                manager.showStatus("Start on launch disabled", isError: false)
            case .requiresApproval:
                manager.showStatus("Approve launch at login in System Settings > Login Items", isError: true)
            case .notFound:
                manager.showStatus("Launch item not found. Move the app into /Applications first.", isError: true)
            @unknown default:
                manager.showStatus("Could not update start on launch", isError: true)
            }
        } catch {
            manager.showStatus("Failed to change start on launch: \(error.localizedDescription)", isError: true)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let matchingProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !matchingProviders.isEmpty else { return false }

        for provider in matchingProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let url = droppedURL(from: item) else { return }
                Task { @MainActor in
                    handleDroppedFile(url)
                }
            }
        }

        return true
    }

    private func handleDroppedFile(_ url: URL) {
        let lowercaseExtension = url.pathExtension.lowercased()

        if lowercaseExtension == "app" {
            pendingDroppedAppURL = url
            manager.showStatus("App received. Now drop an .icns file.", isError: false)
        } else if lowercaseExtension == "icns" {
            pendingDroppedIconURL = url
            manager.showStatus("Icon received. Now drop an app.", isError: false)
        } else {
            manager.showStatus("Only .app bundles and .icns files are supported", isError: true)
            return
        }

        commitPendingDropIfReady()
    }

    private func commitPendingDropIfReady() {
        guard let appURL = pendingDroppedAppURL, let iconURL = pendingDroppedIconURL else { return }
        pendingDroppedAppURL = nil
        pendingDroppedIconURL = nil
        addMapping(appURL: appURL, iconURL: iconURL)
    }
}

private func droppedURL(from item: NSSecureCoding?) -> URL? {
    if let data = item as? Data {
        return NSURL(absoluteURLWithDataRepresentation: data, relativeTo: nil) as URL
    }

    if let url = item as? URL {
        return url
    }

    if let text = item as? String {
        return URL(string: text)
    }

    return nil
}

// MARK: - Mapping Row

struct MappingRow: View {
    let mapping: IconMapping
    @ObservedObject var store: MappingStore
    @ObservedObject var manager: IconManager

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: mapping.appPath))
                .resizable()
                .frame(width: 32, height: 32)
                .cornerRadius(6)

            VStack(alignment: .leading, spacing: 2) {
                Text(mapping.appName)
                    .font(.body.bold())
                Text(URL(fileURLWithPath: mapping.icnsPath).lastPathComponent)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            HStack(spacing: 2) {
                Button { manager.applyIcon(for: mapping) } label: {
                    Image(systemName: "arrow.clockwise.circle")
                }
                .help("Apply icon")

                Button { resetToDefault() } label: {
                    Image(systemName: "arrow.uturn.backward.circle")
                }
                .help("Reset to default icon and remove mapping")

                Button { store.remove(mapping) } label: {
                    Image(systemName: "trash.circle")
                        .foregroundColor(.red)
                }
                .help("Remove mapping")
            }
            .buttonStyle(.borderless)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.06)))
    }

    private func resetToDefault() {
        guard manager.revertIcon(for: mapping) else { return }
        store.remove(mapping)
    }
}
