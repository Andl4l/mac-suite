import Carbon
import Cocoa
import SwiftUI
import Vision

// MARK: - Models

enum OCRLanguagePreset: String, CaseIterable, Identifiable {
    case ruEn
    case enOnly
    case auto

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ruEn: return "RU + EN"
        case .enOnly: return "EN"
        case .auto: return "Auto"
        }
    }
    var recognitionLanguages: [String] {
        switch self {
        case .ruEn: return ["ru-RU", "en-US"]
        case .enOnly: return ["en-US"]
        case .auto: return []
        }
    }
}

struct OCRHistoryItem: Identifiable {
    let id = UUID()
    let text: String
    let date: Date
}

// MARK: - Store

final class OCRStore: ObservableObject {
    @Published var history: [OCRHistoryItem] = []
    @Published var languagePreset: OCRLanguagePreset {
        didSet { UserDefaults.standard.set(languagePreset.rawValue, forKey: "ocrLang") }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            UserDefaults.standard.set(launchAtLogin, forKey: "launchAtLogin")
            updateLaunchAgent(enabled: launchAtLogin)
        }
    }
    @Published var statusMessage: String = "Press ⌘⇧2 or click Capture"
    @Published var isBusy = false

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.andl4l.snapocr.plist")
    }

    init() {
        let raw = UserDefaults.standard.string(forKey: "ocrLang") ?? OCRLanguagePreset.ruEn.rawValue
        self.languagePreset = OCRLanguagePreset(rawValue: raw) ?? .ruEn
        self.launchAtLogin = UserDefaults.standard.bool(forKey: "launchAtLogin")
    }

    func captureAndRecognize() {
        guard !isBusy else { return }
        isBusy = true
        statusMessage = "Select screen region…"

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapocr-\(UUID().uuidString).png")

        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-i", "-x", tmpURL.path]

            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusMessage = "screencapture failed"
                }
                return
            }

            defer { try? FileManager.default.removeItem(at: tmpURL) }

            guard proc.terminationStatus == 0,
                  FileManager.default.fileExists(atPath: tmpURL.path),
                  let image = NSImage(contentsOf: tmpURL),
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusMessage = "Cancelled"
                }
                return
            }

            self.runVisionOCR(on: cgImage)
        }
    }

    private func runVisionOCR(on cgImage: CGImage) {
        let request = VNRecognizeTextRequest { [weak self] req, err in
            guard let self = self else { return }
            if let err = err {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusMessage = "OCR error: \(err.localizedDescription)"
                }
                return
            }
            let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
            let lines = observations.compactMap { $0.topCandidates(1).first?.string }
            let result = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

            DispatchQueue.main.async {
                self.isBusy = false
                if result.isEmpty {
                    self.statusMessage = "No text found"
                    self.notify(title: "SnapOCR", body: "No text detected in selection.")
                    return
                }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(result, forType: .string)

                self.history.insert(OCRHistoryItem(text: result, date: Date()), at: 0)
                if self.history.count > 10 {
                    self.history.removeLast(self.history.count - 10)
                }
                self.statusMessage = "Copied \(result.count) chars"
                let snippet = String(result.prefix(72)).replacingOccurrences(of: "\n", with: " ")
                self.notify(title: "SnapOCR: Copied", body: snippet)
            }
        }

        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if !languagePreset.recognitionLanguages.isEmpty {
            request.recognitionLanguages = languagePreset.recognitionLanguages
        } else {
            if #available(macOS 13.0, *) {
                request.automaticallyDetectsLanguage = true
            }
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            DispatchQueue.main.async {
                self.isBusy = false
                self.statusMessage = "Vision failed"
            }
        }
    }

    func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        statusMessage = "Copied \(text.count) chars"
    }

    func clearHistory() {
        history.removeAll()
        statusMessage = "History cleared"
    }

    private func notify(title: String, body: String) {
        let eTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let eBody = body.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "display notification \"\(eBody)\" with title \"\(eTitle)\""
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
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
          <string>com.andl4l.snapocr</string>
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

// MARK: - SwiftUI Panel View

struct SnapOCRView: View {
    @ObservedObject var store: OCRStore
    var onCapture: () -> Void
    var onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                Text("SnapOCR")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Text("⌘⇧2")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            }

            Button(action: onCapture) {
                HStack {
                    Image(systemName: "viewfinder")
                    Text(store.isBusy ? "Capturing…" : "Capture Screen Region")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isBusy)

            HStack {
                Text("Language")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                Spacer()
                Picker("", selection: $store.languagePreset) {
                    ForEach(OCRLanguagePreset.allCases) { p in
                        Text(p.title).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 176)
            }

            Divider()

            if store.history.isEmpty {
                Text(store.statusMessage)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.history) { item in
                            Button(action: { store.copy(item.text) }) {
                                HStack(alignment: .top, spacing: 8) {
                                    Text(item.text)
                                        .font(.system(size: 11.5))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .foregroundColor(.primary)
                                    Spacer(minLength: 4)
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }

            Divider()

            HStack {
                Toggle("Launch at login", isOn: $store.launchAtLogin)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                Spacer()
                if !store.history.isEmpty {
                    Button("Clear") { store.clearHistory() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Button("Quit") { onQuit() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
            }
        }
        .padding(14)
        .frame(width: 288)
    }
}

// MARK: - Hotkey Helper & AppKit Shell

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private var globalHotKeyHandler: (() -> Void)?

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = OCRStore()
    private var statusItem: NSStatusItem!
    private var panel: FloatingPanel!
    private var hostingController: NSHostingController<SnapOCRView>!
    private var hotKeyRef: EventHotKeyRef?
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "SnapOCR")
            btn.image?.isTemplate = true
            btn.target = self
            btn.action = #selector(togglePanel)
        }

        let rootView = SnapOCRView(
            store: store,
            onCapture: { [weak self] in
                self?.hidePanel()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self?.store.captureAndRecognize()
                }
            },
            onQuit: { NSApp.terminate(nil) }
        )
        hostingController = NSHostingController(rootView: rootView)

        let visualEffect = NSVisualEffectView()
        visualEffect.material = .popover
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 12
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

        panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 288, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = visualEffect

        registerHotKey()

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.panel.isVisible else { return }
            self.hidePanel()
        }
    }

    private func registerHotKey() {
        globalHotKeyHandler = { [weak self] in
            self?.store.captureAndRecognize()
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            globalHotKeyHandler?()
            return noErr
        }, 1, &spec, nil, nil)

        // Cmd + Shift + 2 (kVK_ANSI_2 = 19)
        let hotKeyID = EventHotKeyID(signature: OSType(0x534F4352), id: 1)
        RegisterEventHotKey(UInt32(19), UInt32(cmdKey | shiftKey), hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            hidePanel()
            return
        }
        hostingController.view.layoutSubtreeIfNeeded()
        let fitted = hostingController.view.fittingSize
        let height = min(max(fitted.height, 180), 420)
        panel.setContentSize(NSSize(width: 288, height: height))

        if let btn = statusItem.button, let win = btn.window {
            let rect = win.convertToScreen(btn.convert(btn.bounds, to: nil))
            let screen = NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.main
            let maxX = (screen?.visibleFrame.maxX ?? rect.maxX) - 296
            let x = min(rect.midX - 144, maxX)
            let y = (screen?.visibleFrame.maxY ?? rect.minY) - height - 6
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    private func hidePanel() {
        panel.orderOut(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
