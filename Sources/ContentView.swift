import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @ObservedObject var store: MappingStore
    @ObservedObject var manager: IconManager
    @AppStorage("autoReapply") private var autoReapply = false
    let onPickerFlowChanged: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                Image(systemName: "paintbrush.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                Text("IconSwap")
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
                    Text("Click + to add your first custom icon")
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

            Divider()

            Button("Quit IconSwap") {
                NSApplication.shared.terminate(nil)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .frame(width: 380)
        .onAppear {
            if autoReapply { startWatching() }
        }
    }

    // MARK: - Actions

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

        // Detect the app's CFBundleIconFile
        var iconName = "AppIcon.icns"
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        if let plist = NSDictionary(contentsOf: plistURL),
           let name = plist["CFBundleIconFile"] as? String
        {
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
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))
    }

    private func resetToDefault() {
        guard manager.revertIcon(for: mapping) else { return }
        store.remove(mapping)
    }
}
