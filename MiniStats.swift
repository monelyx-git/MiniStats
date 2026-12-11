// MiniStats — CPU, RAM, disco y red en la barra de menú. Un solo archivo.
import AppKit
import SwiftUI
import Darwin

// MARK: - Métricas

struct Mem { var used: UInt64 = 0, app: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0 }

final class Stats {
    private var prevCPU: (user: UInt64, sys: UInt64, total: UInt64)?
    private var prevNet: (rx: UInt64, tx: UInt64, t: Date)?

    /// % de CPU (usuario, sistema) desde la última lectura.
    func cpu() -> (user: Double, sys: Double) {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, 0) }
        let t = info.cpu_ticks
        let user = UInt64(t.0) + UInt64(t.3), sys = UInt64(t.1), idle = UInt64(t.2)
        let total = user + sys + idle
        defer { prevCPU = (user, sys, total) }
        guard let p = prevCPU, total > p.total else { return (0, 0) }
        let dt = Double(total - p.total)
        return (Double(user - p.user) / dt * 100, Double(sys - p.sys) / dt * 100)
    }

    /// RAM usada (como "Memoria usada" del Monitor de Actividad) y su desglose.
    func ram() -> Mem {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return Mem() }
        let page = UInt64(vm_kernel_page_size)
        let app = (UInt64(vm.internal_page_count) - UInt64(vm.purgeable_count)) * page
        let wired = UInt64(vm.wire_count) * page
        let comp = UInt64(vm.compressor_page_count) * page
        return Mem(used: app + wired + comp, app: app, wired: wired, compressed: comp)
    }

    /// Disco principal: (total, libre) en bytes.
    func disk() -> (total: UInt64, free: UInt64) {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return (UInt64(v?.volumeTotalCapacity ?? 0), UInt64(v?.volumeAvailableCapacityForImportantUsage ?? 0))
    }

    /// Velocidad de red (bytes/s) de bajada y subida.
    func net() -> (down: Double, up: Double) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var ifap: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifap) == 0, let first = ifap {
            var p: UnsafeMutablePointer<ifaddrs>? = first
            while let ifa = p {
                let name = String(cString: ifa.pointee.ifa_name)
                if ifa.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                   name.hasPrefix("en"),
                   let data = ifa.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                    rx += UInt64(data.pointee.ifi_ibytes)
                    tx += UInt64(data.pointee.ifi_obytes)
                }
                p = ifa.pointee.ifa_next
            }
            freeifaddrs(first)
        }
        let now = Date()
        defer { prevNet = (rx, tx, now) }
        guard let p = prevNet else { return (0, 0) }
        let dt = now.timeIntervalSince(p.t)
        guard dt > 0 else { return (0, 0) }
        // Los contadores son de 32 bits y pueden reiniciarse: ignora saltos negativos.
        let d = rx >= p.rx ? Double(rx - p.rx) / dt : 0
        let u = tx >= p.tx ? Double(tx - p.tx) / dt : 0
        return (d, u)
    }
}

// MARK: - Idioma (inglés por defecto, español si la Mac está en español)

enum L10n {
    /// Usa el idioma preferido del sistema. Para forzar uno solo en esta app:
    /// `defaults write local.ministats AppleLanguages '("es")'` (o "en").
    static let isSpanish = Locale.preferredLanguages.first?.lowercased().hasPrefix("es") ?? false
    private static func t(_ en: String, _ es: String) -> String { isSpanish ? es : en }

    static let memory          = t("Memory", "Memoria")
    static let disk            = t("Disk", "Disco")
    static let network         = t("Network", "Red")
    static let user            = t("User", "Usuario")
    static let system          = t("System", "Sistema")
    static let apps            = t("Apps", "Apps")
    static let wired           = t("Wired", "Fijada")
    static let compressed      = t("Compr.", "Compr.")
    static let free            = t("Free", "Libre")
    static let session         = t("Session", "Sesión")
    static let up              = t("Up", "Encendido")
    static let activityMonitor = t("Activity Monitor", "Monitor de Actividad")
    static let quit            = t("Quit", "Salir")
    static let tooltip         = t("CPU · RAM used · Free disk · Network",
                                   "CPU · RAM usada · Disco libre · Red")
}

// MARK: - Formato

/// Compacto para la barra: "16G", "3.5K".
func size(_ bytes: Double, decimals: Bool = true) -> String {
    let units = ["B", "K", "M", "G", "T"]
    var v = bytes, i = 0
    while v >= 1000, i < units.count - 1 { v /= 1024; i += 1 }
    return (decimals && v < 10 && i > 0) ? String(format: "%.1f%@", v, units[i])
                                         : String(format: "%.0f%@", v, units[i])
}

/// Legible para el detalle: "16 GB", "3,5 KB/s".
func pretty(_ bytes: Double) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var v = bytes, i = 0
    while v >= 1000, i < units.count - 1 { v /= 1024; i += 1 }
    let n = (v < 100 && i > 0 && v.rounded() != v) ? String(format: "%.1f", v) : String(format: "%.0f", v)
    return "\(n) \(units[i])"
}

func uptime() -> String {
    let s = Int(ProcessInfo.processInfo.systemUptime)
    let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
    return d > 0 ? "\(d)d \(h)h" : h > 0 ? "\(h)h \(m)m" : "\(m)m"
}

// MARK: - Modelo

@MainActor
final class Model: ObservableObject {
    static let historyLength = 40

    @Published var cpuUser = 0.0
    @Published var cpuSys = 0.0
    @Published var mem = Mem()
    let memTotal = Double(ProcessInfo.processInfo.physicalMemory)
    @Published var diskTotal = 0.0
    @Published var diskFree = 0.0
    @Published var down = 0.0
    @Published var up = 0.0
    @Published var sessionDown = 0.0
    @Published var sessionUp = 0.0
    @Published var cpuHist: [Double] = []
    @Published var downHist: [Double] = []
    @Published var upHist: [Double] = []

    var cpu: Double { cpuUser + cpuSys }

    private let stats = Stats()
    private var last = Date()
    private var lastDisk = Date.distantPast

    init() { _ = stats.cpu(); _ = stats.net() }  // primera lectura para tener base

    func refresh() {
        let c = stats.cpu(); cpuUser = c.user; cpuSys = c.sys
        mem = stats.ram()
        // Calcular el espacio libre "real" es costoso para macOS: cada 30 s basta.
        if Date().timeIntervalSince(lastDisk) > 30 {
            let d = stats.disk(); diskTotal = Double(d.total); diskFree = Double(d.free); lastDisk = Date()
        }
        let n = stats.net(); down = n.down; up = n.up
        let now = Date(); let dt = now.timeIntervalSince(last); last = now
        sessionDown += n.down * dt; sessionUp += n.up * dt
        push(&cpuHist, cpu); push(&downHist, n.down); push(&upHist, n.up)
    }

    private func push(_ a: inout [Double], _ v: Double) {
        a.append(v)
        if a.count > Self.historyLength { a.removeFirst(a.count - Self.historyLength) }
    }
}

// MARK: - Barra de menú (estilo "Stats": etiqueta pequeña arriba, valor abajo)

enum Renderer {
    static let labelFont = NSFont.systemFont(ofSize: 7, weight: .semibold)
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    static let netFont   = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    static let gap: CGFloat = 9   // espacio entre bloques

    static func attr(_ s: String, _ f: NSFont, _ c: NSColor = .black) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c])
    }
    static func width(_ s: String, _ f: NSFont) -> CGFloat { ceil(attr(s, f).size().width) }

    /// Modelos de texto para que cada bloque tenga ancho fijo y no "baile".
    static let labels = ["CPU", "RAM", "SSD"], models = ["100%", "9.9G", "999G"]
    static let widths = zip(labels, models).map { max(width($0, labelFont), width($1, valueFont)) }
    static let netW = width("↓ 999.9K", netFont)
    static let totalWidth = widths.reduce(0, +) + netW + gap * CGFloat(widths.count) + 2

    static func draw(values: [String], down: String, up: String, h: CGFloat, color: NSColor) {
        let dim = color.withAlphaComponent(0.65)
        var x: CGFloat = 1
        for i in widths.indices {
            let w = widths[i]
            let l = attr(labels[i], labelFont, dim), v = attr(values[i], valueFont, color)
            l.draw(at: NSPoint(x: x + (w - l.size().width) / 2, y: h / 2 + 1.5))
            v.draw(at: NSPoint(x: x + (w - v.size().width) / 2, y: h / 2 - 11.5))
            x += w + gap
        }
        // Red: dos líneas, subida arriba y bajada abajo, alineadas a la derecha.
        let u = attr("↑ " + up, netFont, color), d = attr("↓ " + down, netFont, color)
        u.draw(at: NSPoint(x: x + netW - u.size().width, y: h / 2 - 0.5))
        d.draw(at: NSPoint(x: x + netW - d.size().width, y: h / 2 - 10.5))
    }
}

/// Vista que se dibuja dentro del botón de la barra. Redibujarla es mucho más barato
/// que cambiar la imagen del botón (AppKit anima cada cambio de imagen).
final class BarView: NSView {
    var values = ["–", "–", "–"], down = "–", up = "–"
    override func hitTest(_ p: NSPoint) -> NSView? { nil }   // los clics van al botón
    override func draw(_ r: NSRect) {
        // labelColor se adapta al modo claro/oscuro y al tinte de la barra.
        Renderer.draw(values: values, down: down, up: up, h: bounds.height, color: .labelColor)
    }
}

// MARK: - Detalle (popover)

struct Sparkline: View {
    var values: [Double]
    var maxValue: Double
    var tint: Color

    var body: some View {
        GeometryReader { g in
            let pts = points(in: g.size)
            ZStack {
                if pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: g.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height))
                    }
                    .fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(pts) }
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func points(in s: CGSize) -> [CGPoint] {
        let n = Model.historyLength
        let step = s.width / CGFloat(n - 1)
        let offset = CGFloat(n - values.count)   // los datos entran por la derecha
        let top = max(maxValue, 1)
        return values.enumerated().map { i, v in
            CGPoint(x: (offset + CGFloat(i)) * step,
                    y: s.height - CGFloat(min(v / top, 1)) * (s.height - 2) - 1)
        }
    }
}

struct Meter: View {
    var fraction: Double
    var tint: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.08))
                Capsule().fill(tint.gradient)
                    .frame(width: max(5, g.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 5)
    }
}

struct Card<Content: View>: View {
    var icon: String, title: String, value: String, tint: Color
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            content
        }
        .padding(12)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct Caption: View {
    var items: [(String, String)]
    var body: some View {
        HStack(spacing: 10) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 3) {
                    Text(items[i].0).foregroundStyle(.tertiary)
                    Text(items[i].1).foregroundStyle(.secondary)
                }
                .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 10, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

struct DetailView: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(spacing: 8) {
            Card(icon: "cpu", title: "CPU", value: String(format: "%.0f%%", m.cpu), tint: .blue) {
                Sparkline(values: m.cpuHist, maxValue: 100, tint: .blue).frame(height: 30)
                Caption(items: [(L10n.user, String(format: "%.0f%%", m.cpuUser)),
                                (L10n.system, String(format: "%.0f%%", m.cpuSys))])
            }

            Card(icon: "memorychip", title: L10n.memory,
                 value: "\(pretty(Double(m.mem.used))) / \(pretty(m.memTotal))", tint: .purple) {
                Meter(fraction: Double(m.mem.used) / m.memTotal, tint: .purple)
                Caption(items: [(L10n.apps, pretty(Double(m.mem.app))),
                                (L10n.wired, pretty(Double(m.mem.wired))),
                                (L10n.compressed, pretty(Double(m.mem.compressed)))])
            }

            Card(icon: "internaldrive", title: L10n.disk,
                 value: "\(pretty(m.diskTotal - m.diskFree)) / \(pretty(m.diskTotal))", tint: .orange) {
                Meter(fraction: (m.diskTotal - m.diskFree) / max(m.diskTotal, 1), tint: .orange)
                Caption(items: [(L10n.free, pretty(m.diskFree))])
            }

            Card(icon: "arrow.up.arrow.down", title: L10n.network, value: "", tint: .teal) {
                ZStack {
                    let top = max((m.downHist + m.upHist).max() ?? 0, 1024)
                    Sparkline(values: m.upHist, maxValue: top, tint: .pink)
                    Sparkline(values: m.downHist, maxValue: top, tint: .teal)
                }
                .frame(height: 30)
                HStack {
                    Label(pretty(m.down) + "/s", systemImage: "arrow.down")
                        .foregroundStyle(.teal)
                    Spacer()
                    Label(pretty(m.up) + "/s", systemImage: "arrow.up")
                        .foregroundStyle(.pink)
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                Caption(items: [(L10n.session + " ↓", pretty(m.sessionDown)), ("↑", pretty(m.sessionUp))])
            }

            HStack(spacing: 12) {
                Text("\(L10n.up) \(uptime())")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                Spacer()
                FooterButton(icon: "waveform.path.ecg", help: L10n.activityMonitor) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                }
                FooterButton(icon: "power", help: L10n.quit) { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
        .padding(12)
        .frame(width: 290)
        .animation(.smooth(duration: 0.4), value: m.cpuHist)
    }
}

final class Hover: ObservableObject { @Published var on = false }

struct FooterButton: View {
    var icon: String, help: String, action: () -> Void
    @StateObject private var h = Hover()
    private var hover: Bool { h.on }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hover ? .primary : .secondary)
                .frame(width: 24, height: 24)
                .background(.primary.opacity(hover ? 0.08 : 0), in: Circle())
        }
        .buttonStyle(.plain)
        .onHover { h.on = $0 }
        .help(help)
    }
}

// MARK: - Panel de detalle (colocado a mano, justo debajo de la barra de menú)

final class DetailPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(content: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]

        // Fondo translúcido con esquinas redondeadas, como un menú del sistema.
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 14
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        blur.layer?.borderWidth = 0.5
        blur.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor

        content.translatesAutoresizingMaskIntoConstraints = false
        blur.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            content.topAnchor.constraint(equalTo: blur.topAnchor),
            content.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        contentView = blur
        setContentSize(content.fittingSize)
    }

    /// Lo coloca centrado bajo el botón, 6 pt por debajo de la barra y dentro de la pantalla.
    func show(below button: NSStatusBarButton) {
        guard let bw = button.window, let screen = bw.screen ?? NSScreen.main else { return }
        let b = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let menuBarBottom = min(b.minY, screen.visibleFrame.maxY)
        let vf = screen.visibleFrame
        let w = frame.width, h = frame.height
        let x = min(max(b.midX - w / 2, vf.minX + 8), vf.maxX - w - 8)
        setFrameOrigin(NSPoint(x: x, y: menuBarBottom - h - 6))
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = 1 }
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model = Model()
    private var panel: DetailPanel?
    private var monitors: [Any] = []
    private var timer: Timer?
    private var lastKey = ""
    private let bar = BarView()

    func applicationDidFinishLaunching(_ n: Notification) {
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.length = Renderer.totalWidth
        if let b = item.button {
            bar.frame = b.bounds
            bar.autoresizingMask = [.width, .height]
            b.addSubview(bar)
        }
        item.button?.toolTip = L10n.tooltip

        update()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer?.tolerance = 0.5
    }

    @objc private func toggle() {
        if panel != nil { closePanel(); return }
        guard let button = item.button else { return }
        // La vista solo existe mientras el panel está abierto: cerrado no gasta CPU.
        let p = DetailPanel(content: NSHostingView(rootView: DetailView(m: model)))
        p.show(below: button)
        panel = p
        // Cerrar al hacer clic fuera (en otra app) o con Esc.
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel() }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            if e.keyCode == 53 { MainActor.assumeIsolated { self?.closePanel() }; return nil }
            return e
        }) { monitors.append(l) }
    }

    private func closePanel() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        guard let p = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; p.animator().alphaValue = 0 },
                                             completionHandler: { p.orderOut(nil) })
    }

    private func update() {
        model.refresh()
        let values = [String(format: "%.0f%%", model.cpu),
                      size(Double(model.mem.used)),
                      size(model.diskFree, decimals: false)]
        let down = size(model.down), up = size(model.up)
        // Solo redibuja si algo cambió.
        let key = values.joined(separator: "|") + down + up
        guard key != lastKey else { return }
        lastKey = key
        bar.values = values; bar.down = down; bar.up = up
        bar.needsDisplay = true
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)  // sin ícono en el Dock
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
