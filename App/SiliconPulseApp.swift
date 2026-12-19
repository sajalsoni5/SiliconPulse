import ServiceManagement
import SwiftUI
import AppKit

@main
@MainActor
final class SiliconPulseApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    static func main() {
        let delegate = SiliconPulseApp()
        let app = NSApplication.shared
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private enum Layout {
        static let column: CGFloat = 30
        static let networkX = column * 4 + 2
    }

    private lazy var status: NSStatusItem = {
        // Give AppKit a starting position, leaving saved user placement intact.
        let name = "SiliconPulse"
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position " + name: 320.0])
        let item = NSStatusBar.system.statusItem(withLength: Layout.networkX)
        item.autosaveName = name
        item.isVisible = true
        return item
    }()
    private lazy var timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "metrics", qos: .utility))
    private var readings = ["CPU", "GPU", "RAM", "SSD"].map { Reading($0) }
    private var rates = NetworkRates()
    private var gpuValues = GPUValues()
    private var gpuTask: Task<Void, Never>?
    private var selection = 2

    private func refreshGPUTracking() {
        gpuTask?.cancel()
        gpuTask = nil
        gpuValues = GPUValues()
        guard selection == 1, panel != nil else { return }
        gpuTask = Task.detached(priority: .utility) { [weak self] in
            let telemetry = GPUTelemetry()
            _ = telemetry.sample()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2), tolerance: .milliseconds(200)) }
                catch { return }
                let values = telemetry.sample()
                await self?.displayGPU(values)
            }
        }
    }

    private func displayGPU(_ values: GPUValues) {
        guard !Task.isCancelled, selection == 1, gpuValues != values,
              let controller = panel?.contentViewController as? NSHostingController<Details> else { return }
        gpuValues = values
        controller.rootView = details()
    }
    private var panel: NSPopover?
    private var clickMonitors: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ask before creating the status item or starting any sampling.
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "menuBarSetupCompleted") {
            let alert = NSAlert()
            alert.messageText = "Show SiliconPulse in the menu bar?"
            alert.informativeText = "SiliconPulse shows CPU, GPU, memory, storage and network activity in the menu bar. Click the readings for details or right-click to quit."
            if #available(macOS 26, *) {
                alert.informativeText += "\n\nIf the readings don’t appear, turn on SiliconPulse in System Settings → Menu Bar → Allow in the Menu Bar."
            }
            let login = NSButton(checkboxWithTitle: "Start at Login", target: nil, action: nil)
            login.sizeToFit()
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
            alert.accessoryView = login
            alert.addButton(withTitle: "Show in Menu Bar")
            alert.addButton(withTitle: "Quit").keyEquivalent = "\u{1b}"
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else {
                NSApp.terminate(nil)
                return
            }
            defaults.set(true, forKey: "menuBarSetupCompleted")
            if (login.state == .on) != (SMAppService.mainApp.status == .enabled) {
                setLoginEnabled(login.state == .on)
            }
        }
        status.button?.target = self
        status.button?.action = #selector(toggle)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        drawStatus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.checkMenuBarSpace()
        }
        let sampler = Sampler()
        timer.setEventHandler { [weak self] in
            let values = sampler.sample()
            let network = sampler.network.sample()
            DispatchQueue.main.async { self?.update(values, network) }
        }
        timer.schedule(deadline: .now(), repeating: .seconds(5), leeway: .seconds(1))
        timer.resume()
    }

    private func update(_ values: [Reading], _ network: NetworkRates) {
        let oldReadings = readings
        let networkChanged = rates != network
        let percentChanged = !readings.elementsEqual(values) { $0.percent == $1.percent }
        rates = network
        readings = values
        if networkChanged || percentChanged { drawStatus() }
        checkMenuBarSpace()

        guard let controller = panel?.contentViewController as? NSHostingController<Details> else { return }
        // Only the device tabs show per-core or processing stage readings.
        if selection == 2 {
            if !networkChanged && !percentChanged &&
                oldReadings.elementsEqual(values, by: { $0.detail == $1.detail }) { return }
        } else if oldReadings[selection] == values[selection] {
            return
        }
        controller.rootView = details()
    }

    private func details() -> Details {
        Details(gpu: gpuValues, values: readings, rates: rates, selection: selection) { [weak self] tab in
            guard let self, let controller = self.panel?.contentViewController as? NSHostingController<Details> else { return }
            self.selection = tab
            self.refreshGPUTracking()
            controller.rootView = self.details()
        }
    }

    private var compact = false
    private var readingsWidth = Layout.networkX
    private var consecutiveOverflows = 0

    private func checkMenuBarSpace() {
        // A hidden item doesn't tell us whether the readings fit.
        guard let window = status.button?.window, let screen = window.screen,
              window.occlusionState.contains(.visible), !window.frame.isEmpty else {
            consecutiveOverflows = 0
            return
        }
        let available = screen.auxiliaryTopRightArea ?? screen.frame
        let frame = window.frame
        if compact {
            // Menu bar items expand to the left. Preserve the window's padding.
            let extraWidth = max(0, readingsWidth - NSStatusBar.system.thickness)
            guard frame.minX - extraWidth >= available.minX,
                  frame.maxX <= available.maxX else { return }
            compact = false
            status.button?.image = nil
            status.button?.toolTip = nil
        } else {
            guard frame.minX < available.minX || frame.maxX > available.maxX else {
                consecutiveOverflows = 0
                return
            }
            consecutiveOverflows += 1
            guard consecutiveOverflows >= 2 else { return }
            consecutiveOverflows = 0
            compact = true
            status.button?.title = ""
            status.length = NSStatusItem.squareLength
        }
        drawStatus()
    }

    private func drawStatus() {
        guard let button = status.button else { return }
        button.cell?.wraps = true
        button.cell?.usesSingleLineMode = false
        let style = NSMutableParagraphStyle()
        style.alignment = .left
        style.lineBreakMode = .byClipping
        style.minimumLineHeight = 11
        style.maximumLineHeight = 11
        style.tabStops = (0..<4).map {
            NSTextTab(textAlignment: .center, location: (CGFloat($0) + 0.5) * Layout.column)
        } + [NSTextTab(textAlignment: .left, location: Layout.networkX)]
        var networkWidth: CGFloat = 0
        func row(_ columns: [String], _ network: String, size: CGFloat, newline: Bool = false) -> NSAttributedString {
            let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
            networkWidth = max(networkWidth, (network as NSString).size(withAttributes: [.font: font]).width)
            return NSAttributedString(string: "\t" + columns.joined(separator: "\t") + "\t" + network + (newline ? "\n" : ""),
                               attributes: [.paragraphStyle: style, .baselineOffset: -4,
                                            .font: font])
        }
        let title = NSMutableAttributedString(attributedString: row(readings.map(\.value), "↑ " + rates.upload, size: 9.5, newline: true))
        title.append(row(readings.map(\.name), "↓ " + rates.download, size: 9))
        readingsWidth = Layout.networkX + ceil(networkWidth)
        if compact {
            button.setAccessibilityLabel("SiliconPulse overview")
            button.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "SiliconPulse")
            button.toolTip = readings.map { "\($0.name) \($0.value)" }.joined(separator: " · ")
            return
        }
        if status.length != readingsWidth { status.length = readingsWidth }
        button.attributedTitle = title
        button.setAccessibilityLabel(readings.map { "\($0.name) \($0.value)" }.joined(separator: ", ") + ", Upload " + rates.upload + ", Download " + rates.download)
    }

    @objc private func toggleLogin() {
        setLoginEnabled(SMAppService.mainApp.status != .enabled)
    }

    private func setLoginEnabled(_ enabled: Bool) {
        let service = SMAppService.mainApp
        let alert = NSAlert()
        do {
            if enabled {
                if service.status != .requiresApproval { try service.register() }
                guard service.status == .requiresApproval else { return }
                alert.messageText = "Allow SiliconPulse to start at login"
                alert.informativeText = "Enable SiliconPulse in Login Items in System Settings."
            } else {
                try service.unregister()
                return
            }
        } catch {
            alert.messageText = "Couldn’t change Start at Login"
            alert.informativeText = error.localizedDescription
        }
        alert.addButton(withTitle: "Open Login Items")
        alert.addButton(withTitle: "Close")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func uninstall() {
        let app = Bundle.main.bundleURL
        let applications = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        let installed = applications.contains { $0.standardizedFileURL.path == app.deletingLastPathComponent().standardizedFileURL.path }
        let alert = NSAlert()
        alert.messageText = installed ? "Uninstall SiliconPulse?" : "Reset SiliconPulse and quit?"
        alert.informativeText = "This turns off Start at Login and clears your setup choices. macOS may keep its Menu Bar settings entry."
        if installed {
            alert.informativeText += "\n\nThis copy will move to the Trash:\n" + app.path
        }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: installed ? "Uninstall" : "Reset and Quit").hasDestructiveAction = true
        NSApp.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        let service = SMAppService.mainApp
        if service.status == .enabled || service.status == .requiresApproval {
            do {
                try service.unregister()
            } catch {
                let failure = NSAlert(error: error)
                failure.messageText = "Couldn’t remove the login item. SiliconPulse is still installed."
                failure.runModal()
                return
            }
        }
        UserDefaults.standard.removeObject(forKey: "menuBarSetupCompleted")
        NSStatusBar.system.removeStatusItem(status)
        if installed {
            do {
                try FileManager.default.trashItem(at: app, resultingItemURL: nil)
            } catch {
                let failure = NSAlert()
                failure.messageText = "Move SiliconPulse to the Trash in Finder"
                failure.informativeText = "Setup was reset and Start at Login is off. macOS couldn’t move the app to the Trash. " + error.localizedDescription
                failure.addButton(withTitle: "Show in Finder and Quit")
                failure.runModal()
                NSWorkspace.shared.activateFileViewerSelecting([app])
            }
        }
        NSApp.terminate(nil)
    }

    @objc private func toggle() {
        guard let button = status.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            panel?.close()
            let menu = NSMenu()
            let login = menu.addItem(withTitle: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
            menu.addItem(.separator())
            menu.addItem(withTitle: "Uninstall SiliconPulse…", action: #selector(uninstall), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Quit SiliconPulse", action: #selector(NSApplication.terminate(_:)),
                         keyEquivalent: "q").target = NSApp
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
            return
        }
        let point = button.convert(button.window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        let column = Int(floor((point.x - button.bounds.midX + status.length / 2) / Layout.column))
        let target = !compact && NSApp.currentEvent?.type == .leftMouseUp ? min(2, max(0, column)) : 2
        if let panel {
            if target == selection { panel.performClose(nil); return }
            panel.close()
        }
        selection = target
        gpuValues = GPUValues()
        let popup = NSPopover()
        popup.behavior = .transient
        popup.animates = false
        popup.delegate = self
        let controller = NSHostingController(rootView: details())
        popup.contentViewController = controller
        popup.contentSize = controller.view.fittingSize
        panel = popup
        popup.show(relativeTo: button.bounds.insetBy(dx: 0, dy: -4), of: button, preferredEdge: .minY)
        guard popup.isShown else { panel = nil; return }
        refreshGPUTracking()
        removeClickMonitors()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak popup] _ in
            popup?.close()
        }) {
            clickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak popup, weak button] event in
            if event.window !== popup?.contentViewController?.view.window && event.window !== button?.window {
                popup?.close()
            }
            return event
        }) {
            clickMonitors.append(local)
        }
    }

    private func removeClickMonitors() {
        clickMonitors.forEach { NSEvent.removeMonitor($0) }
        clickMonitors.removeAll()
    }

    func popoverDidClose(_ notification: Notification) {
        guard notification.object as? NSPopover === panel else { return }
        removeClickMonitors()
        panel = nil
        refreshGPUTracking()
    }
}

private struct Details: View {
    let gpu: GPUValues
    let values: [Reading]
    let rates: NetworkRates
    let selection: Int
    let select: (Int) -> Void
    private let colors: [Color] = [.blue, .purple, .teal, .orange]

    var body: some View {
        VStack(spacing: 12) {
            Picker("View", selection: Binding(get: { selection }, set: select)) {
                Text("CPU").tag(0)
                Text("GPU").tag(1)
                Text("Overview").tag(2)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            if selection == 2 {
                ForEach(values.indices, id: \.self) { i in
                    meter(values[i], color: colors[i])
                }
                Divider()
                HStack {
                    Label("Download", systemImage: "arrow.down").foregroundStyle(.secondary)
                    Spacer()
                    Text(rates.download).monospacedDigit()
                }
                HStack {
                    Label("Upload", systemImage: "arrow.up").foregroundStyle(.secondary)
                    Spacer()
                    Text(rates.upload).monospacedDigit()
                }
            } else {
                let device = values[selection]
                meter(device, color: colors[selection])
                Divider()
                if selection == 0 {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(device.parts, id: \.name) { core in
                                HStack {
                                    Text(core.name).frame(width: 56, alignment: .leading)
                                    ProgressView(value: Double(core.percent ?? 0), total: 100)
                                    Text(core.value).monospacedDigit().frame(width: 42, alignment: .trailing)
                                }
                                .frame(height: 18)
                            }
                        }
                    }
                    .frame(height: CGFloat(min(15, device.parts.count)) * 26)
                } else {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Avg. power", systemImage: "bolt.fill")
                            Text(gpu.power).font(.title3.bold()).monospacedDigit()
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Label("Avg. active clock", systemImage: "speedometer")
                            Text(gpu.clock).font(.title3.bold()).monospacedDigit()
                        }
                    }
                    Divider()
                    ForEach(device.parts, id: \.name) { stage in
                        meter(stage, color: .purple)
                    }
                    Text("This GPU reports utilization by processing stage. Individual core usage is unavailable.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            HStack {
                Label("SiliconPulse", systemImage: "gauge.with.dots.needle.50percent")
                    .font(.headline)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
        }
        .padding(16)
        .frame(width: 332)
    }

    private func meter(_ reading: Reading, color: Color) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(reading.name).bold()
                Text(reading.detail).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(reading.value).monospacedDigit().bold()
            }
            ProgressView(value: Double(reading.percent ?? 0), total: 100).tint(color)
        }
    }
}
