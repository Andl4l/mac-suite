import Cocoa
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Models

enum ShelfEdge: String, CaseIterable {
    case right
    case left

    var title: String { self == .right ? "Right Edge" : "Left Edge" }
}

enum ShelfPayload {
    case file(URL)
    case text(String)
}

struct ShelfItem: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let payload: ShelfPayload
    let icon: NSImage
    let addedAt: Date = Date()
}

// MARK: - State Store

final class ShelfStore: ObservableObject {
    @Published var items: [ShelfItem] = []
    @Published var edge: ShelfEdge {
        didSet {
            UserDefaults.standard.set(edge.rawValue, forKey: "shelfEdge")
            onEdgeChanged?()
        }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            UserDefaults.standard.set(launchAtLogin, forKey: "launchAtLogin")
            updateLaunchAgent(enabled: launchAtLogin)
        }
    }
    @Published var isDropTargeted = false

    var onEdgeChanged: (() -> Void)?
    var onItemsChanged: (() -> Void)?

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.andl4l.dropshelf.plist")
    }

    init() {
        let raw = UserDefaults.standard.string(forKey: "shelfEdge") ?? ShelfEdge.right.rawValue
        self.edge = ShelfEdge(rawValue: raw) ?? .right
        self.launchAtLogin = UserDefaults.standard.bool(forKey: "launchAtLogin")
    }

    func addFile(_ url: URL) {
        if items.contains(where: {
            if case .file(let existing) = $0.payload { return existing.standardizedFileURL == url.standardizedFileURL }
            return false
        }) {
            return
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 28, height: 28)
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let sizeBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let sizeText: String
        if sizeBytes > 0 {
            let fmt = ByteCountFormatter()
            fmt.countStyle = .file
            sizeText = fmt.string(fromByteCount: sizeBytes)
        } else {
            sizeText = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? "Folder" : "File"
        }
        let item = ShelfItem(title: url.lastPathComponent, subtitle: sizeText, payload: .file(url), icon: icon)
        DispatchQueue.main.async {
            self.items.insert(item, at: 0)
            self.onItemsChanged?()
        }
    }

    func addText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preview = String(trimmed.prefix(48)).replacingOccurrences(of: "\n", with: " ")
        let icon = NSImage(systemSymbolName: "doc.text", accessibilityDescription: "Text snippet")
            ?? NSWorkspace.shared.icon(for: .plainText)
        let item = ShelfItem(title: preview, subtitle: "\(trimmed.count) chars", payload: .text(trimmed), icon: icon)
        DispatchQueue.main.async {
            self.items.insert(item, at: 0)
            self.onItemsChanged?()
        }
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        onItemsChanged?()
    }

    func clearAll() {
        items.removeAll()
        onItemsChanged?()
    }

    func copyItem(_ item: ShelfItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item.payload {
        case .file(let url):
            pb.writeObjects([url as NSURL])
        case .text(let str):
            pb.setString(str, forType: .string)
        }
    }

    func revealItem(_ item: ShelfItem) {
        if case .file(let url) = item.payload {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            copyItem(item)
        }
    }

    private func updateLaunchAgent(enabled: Bool) {
        let fm = FileManager.default
        if !enabled {
            try? fm.removeItem(at: launchAgentURL)
            return
        }
        guard let execPath = Bundle.main.executablePath else { return }
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>Label</key>
          <string>com.andl4l.dropshelf</string>
          <key>ProgramArguments</key>
          <array>
            <string>\(execPath)</string>
          </array>
          <key>RunAtLoad</key>
          <true/>
        </dict>
        </plist>
        """
        try? fm.createDirectory(at: launchAgentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? plist.write(to: launchAgentURL, atomically: true, encoding: .utf8)
    }
}

// MARK: - SwiftUI Shelf View

struct ShelfView: View {
    @ObservedObject var store: ShelfStore
    var onClose: () -> Void
    var onQuit: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text("DropShelf")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Menu {
                    ForEach(ShelfEdge.allCases, id: \.self) { edge in
                        Button(action: { store.edge = edge }) {
                            HStack {
                                Text(edge.title)
                                if store.edge == edge {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                    Divider()
                    Toggle("Launch at login", isOn: $store.launchAtLogin)
                    Divider()
                    Button("Clear shelf") { store.clearAll() }
                    Button("Quit DropShelf") { onQuit() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 22, height: 22)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }

            Divider()

            // Drop zone / items list
            if store.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(store.isDropTargeted ? .accentColor : .secondary)
                    Text("Drop files, images, or text")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary)
                    Text("Park items while switching spaces")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 118)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(
                            store.isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                            style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])
                        )
                )
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.items) { item in
                            ShelfRow(item: item, store: store)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }

            // Footer
            HStack {
                Text("\(store.items.count) item\(store.items.count == 1 ? "" : "s")")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.secondary)
                Spacer()
                if !store.items.isEmpty {
                    Button("Clear") { store.clearAll() }
                        .font(.system(size: 11, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(14)
        .frame(width: 268)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.clear)
        )
        .onDrop(of: [.fileURL, .plainText], isTargeted: $store.isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                    if let url = data as? URL {
                        store.addFile(url)
                    } else if let raw = data as? Data,
                              let str = String(data: raw, encoding: .utf8),
                              let url = URL(string: str) {
                        store.addFile(url)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { data, _ in
                    if let str = data as? String {
                        store.addText(str)
                    } else if let raw = data as? Data, let str = String(data: raw, encoding: .utf8) {
                        store.addText(str)
                    }
                }
            }
        }
        return accepted
    }
}

struct ShelfRow: View {
    let item: ShelfItem
    @ObservedObject var store: ShelfStore

    var body: some View {
        HStack(spacing: 9) {
            Image(nsImage: item.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            Button(action: { store.copyItem(item) }) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("Copy")

            Button(action: { store.remove(item) }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help("Remove")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.primary.opacity(0.06))
        )
        .onTapGesture(count: 2) { store.revealItem(item) }
        .onDrag {
            switch item.payload {
            case .file(let url):
                return NSItemProvider(object: url as NSURL)
            case .text(let str):
                return NSItemProvider(object: str as NSString)
            }
        }
    }
}

// MARK: - AppKit Shell

final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ShelfStore()
    private var statusItem: NSStatusItem!
    private var panel: ShelfPanel!
    private var hostingController: NSHostingController<ShelfView>!
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: "DropShelf")
            btn.image?.isTemplate = true
            btn.target = self
            btn.action = #selector(togglePanel)
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let rootView = ShelfView(
            store: store,
            onClose: { [weak self] in self?.hidePanel() },
            onQuit: { NSApp.terminate(nil) }
        )
        hostingController = NSHostingController(rootView: rootView)

        let visualEffect = NSVisualEffectView()
        visualEffect.material = .popover
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 1
        visualEffect.layer?.borderColor = NSColor.separatorColor.cgColor

        let hv = hostingController.view
        hv.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(hv)
        NSLayoutConstraint.activate([
            hv.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            hv.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            hv.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            hv.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor),
        ])

        panel = ShelfPanel(
            contentRect: NSRect(x: 0, y: 0, width: 268, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = visualEffect

        store.onEdgeChanged = { [weak self] in
            self?.positionPanel()
        }
        store.onItemsChanged = { [weak self] in
            self?.resizeAndPositionPanel()
            self?.updateBadge()
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.hidePanel()
                return nil
            }
            return event
        }
    }

    @objc private func togglePanel() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: panel.isVisible ? "Hide Shelf" : "Show Shelf", action: #selector(showOrHide), keyEquivalent: "")
            menu.addItem(withTitle: "Switch to \(store.edge == .right ? "Left" : "Right") Edge", action: #selector(flipEdge), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Clear Shelf", action: #selector(clearShelf), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit DropShelf", action: #selector(quitApp), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        showOrHide()
    }

    @objc private func showOrHide() {
        if panel.isVisible {
            hidePanel()
        } else {
            resizeAndPositionPanel()
            panel.orderFrontRegardless()
            panel.makeKey()
        }
    }

    @objc private func flipEdge() {
        store.edge = store.edge == .right ? .left : .right
    }

    @objc private func clearShelf() {
        store.clearAll()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func hidePanel() {
        panel.orderOut(nil)
    }

    private func updateBadge() {
        if let btn = statusItem.button {
            btn.title = store.items.isEmpty ? "" : " \(store.items.count)"
        }
    }

    private func resizeAndPositionPanel() {
        hostingController.view.layoutSubtreeIfNeeded()
        let fitted = hostingController.view.fittingSize
        let height = min(max(fitted.height, 190), 460)
        panel.setContentSize(NSSize(width: 268, height: height))
        positionPanel()
    }

    private func positionPanel() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        let size = panel.frame.size
        let x: CGFloat = store.edge == .right ? (vf.maxX - size.width - 10) : (vf.minX + 10)
        let y: CGFloat = vf.midY - size.height / 2
        panel.setFrameOrigin(NSPoint(x: x, y: max(vf.minY + 12, y)))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
