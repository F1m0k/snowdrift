// Snowdrift — лёгкий снег для macOS.
// Снег падает поверх окон или на фоне, копится на окнах и Доке, разлетается от мышки.

import Cocoa
import QuartzCore
import ApplicationServices
import ServiceManagement

// MARK: - Язык (русский, если система на русском; иначе английский)

let isRU = (Locale.preferredLanguages.first ?? "en").hasPrefix("ru")
@inline(__always) func L(_ ru: String, _ en: String) -> String { isRU ? ru : en }

let siteURL = URL(string: "https://f1m0k.github.io/snowdrift/")!

// MARK: - Быстрый рандом

var rngState: UInt64 = 0x9E3779B97F4A7C15 ^ UInt64(Date().timeIntervalSince1970 * 1000)
@inline(__always) func frand() -> CGFloat {
    rngState ^= rngState << 13; rngState ^= rngState >> 7; rngState ^= rngState << 17
    return CGFloat(rngState >> 11) / CGFloat(1 << 53)
}
@inline(__always) func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * frand() }

// MARK: - Настройки

enum Prefs {
    static let d = UserDefaults.standard
    static func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
    static func i(_ k: String, _ def: Int) -> Int { d.object(forKey: k) as? Int ?? def }
    static var enabled: Bool { get { b("enabled", true) } set { d.set(newValue, forKey: "enabled") } }
    static var behind: Bool { get { b("behind", false) } set { d.set(newValue, forKey: "behind") } }
    static var intensity: Int { get { i("intensity", 1) } set { d.set(newValue, forKey: "intensity") } }
    static var wind: Int { get { i("wind", 1) } set { d.set(newValue, forKey: "wind") } }
    static var onWindows: Bool { get { b("onWindows", true) } set { d.set(newValue, forKey: "onWindows") } }
    static var onDock: Bool { get { b("onDock", true) } set { d.set(newValue, forKey: "onDock") } }
    static var weather: Bool { get { b("weather", false) } set { d.set(newValue, forKey: "weather") } }
    static var eco: Bool { get { b("eco", false) } set { d.set(newValue, forKey: "eco") } }
}

// MARK: - Текстура снежинки

func makeFlakeImage(core: CGFloat) -> CGImage {
    let s = 48
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let colors = [CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                  CGColor(red: 1, green: 1, blue: 1, alpha: 0.85),
                  CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray
    let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, core, 1])!
    let c = CGPoint(x: CGFloat(s) / 2, y: CGFloat(s) / 2)
    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(s) / 2, options: [])
    return ctx.makeImage()!
}
let crispFlake = makeFlakeImage(core: 0.55)
let softFlake = makeFlakeImage(core: 0.15)

// MARK: - Поверхность, на которой копится снег (верх окна или Дока)

final class Surface {
    static let colW: CGFloat = 2
    let rect: CGRect          // локальный прямоугольник хоста (y вниз)
    let x0: CGFloat, y: CGFloat
    let cols: Int
    var h: [CGFloat]          // высота снега в каждой колонке
    let off: [CGFloat]        // скругление углов: насколько поверхность опускается у краёв
    var vis: [Bool]           // колонка не перекрыта другим окном
    let maxH: CGFloat
    let layer = CAShapeLayer()
    var dirty = true
    var settle = 0
    var spillL: CGFloat = 0, spillR: CGFloat = 0
    private var pts: [CGPoint] = []

    init(rect: CGRect, corner: CGFloat, maxH: CGFloat, parent: CALayer, scale: CGFloat) {
        self.rect = rect; x0 = rect.minX; y = rect.minY; self.maxH = maxH
        let n = max(2, Int(rect.width / Surface.colW))
        cols = n
        h = Array(repeating: 0, count: n)
        vis = Array(repeating: true, count: n)
        off = (0..<n).map { c in
            let xc = (CGFloat(c) + 0.5) * Surface.colW
            let dx = min(xc, rect.width - xc)
            if dx >= corner { return 0 }
            let u = corner - dx
            return corner - sqrt(max(0, corner * corner - u * u))
        }
        layer.fillColor = CGColor(red: 0.97, green: 0.985, blue: 1, alpha: 0.97)
        layer.strokeColor = CGColor(red: 0.74, green: 0.81, blue: 0.92, alpha: 0.85)
        layer.lineWidth = 0.6
        layer.shadowColor = CGColor(gray: 0, alpha: 1)
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 1.6
        layer.shadowOffset = .zero
        layer.contentsScale = scale
        parent.addSublayer(layer)
    }

    @inline(__always) func col(_ x: CGFloat) -> Int? {
        let c = Int(floor((x - x0) / Surface.colW))
        return (c >= 0 && c < cols) ? c : nil
    }
    @inline(__always) func top(_ c: Int) -> CGFloat { y + off[c] - h[c] }
    @inline(__always) func cx(_ c: Int) -> CGFloat { x0 + (CGFloat(c) + 0.5) * Surface.colW }

    // Гауссово «пятно» шириной ~18pt: снежинка рассыпается, а не втыкается столбиком.
    static let kernel: [CGFloat] = {
        let k = (-4...4).map { i -> CGFloat in exp(-CGFloat(i * i) / 8) }
        let s = k.reduce(0, +)
        return k.map { $0 / s }
    }()

    func deposit(_ c: Int, _ area: CGFloat) {
        let dh = area / Surface.colW
        let lim = maxH * rnd(0.9, 1.0)
        for k in -4...4 {
            let i = c + k
            guard i >= 0 && i < cols else { continue }
            // чем выше сугроб, тем хуже налипает — верх получается мягким и ровным
            let fill = max(0, 1 - h[i] / lim)
            h[i] += dh * Surface.kernel[k + 4] * fill
        }
        dirty = true; settle = 90
    }

    /// Осыпание: снег держит угол ~45°, у краёв и на скруглениях скатывается вниз.
    func relax(_ spills: inout [CGPoint]) {
        guard settle > 0 else { return }
        settle -= 1
        let rep = Surface.colW * 0.75
        var moved = false
        for c in 0..<(cols - 1) {
            let d = (h[c] - off[c]) - (h[c + 1] - off[c + 1])
            if d > rep {
                let m = min((d - rep) * 0.5, h[c]); if m > 0.001 { h[c] -= m; h[c + 1] += m; moved = true }
            } else if -d > rep {
                let m = min((-d - rep) * 0.5, h[c + 1]); if m > 0.001 { h[c + 1] -= m; h[c] += m; moved = true }
            }
        }
        // мягкое сглаживание — сугроб выглядит пушистым, а не пиксельным
        var prev = h[0]
        for c in 1..<(cols - 1) {
            let cur = h[c]
            h[c] = cur * 0.8 + (prev + h[c + 1]) * 0.1
            prev = cur
        }
        // с краёв снег сыплется вниз
        if h[0] > rep { let m = (h[0] - rep) * 0.5; h[0] -= m; spillL += m * Surface.colW; moved = true }
        if h[cols - 1] > rep { let m = (h[cols - 1] - rep) * 0.5; h[cols - 1] -= m; spillR += m * Surface.colW; moved = true }
        if spillL > 5 { spillL -= 5; spills.append(CGPoint(x: x0 - 1, y: top(0) - 1)) }
        if spillR > 5 { spillR -= 5; spills.append(CGPoint(x: x0 + rect.width + 1, y: top(cols - 1) - 1)) }
        if moved { dirty = true }
    }

    func rebuild() {
        let p = CGMutablePath()
        var c = 0
        let cw = Surface.colW
        while c < cols {
            if !vis[c] || h[c] < 0.3 { c += 1; continue }
            var e = c
            while e < cols && vis[e] && h[e] >= 0.3 { e += 1 }
            // верхний контур — гладкая кривая через середины точек
            pts.removeAll(keepingCapacity: true)
            pts.append(CGPoint(x: x0 + CGFloat(c) * cw, y: y + off[c] + 0.5))
            for i in c..<e { pts.append(CGPoint(x: cx(i), y: y + off[i] - h[i])) }
            pts.append(CGPoint(x: x0 + CGFloat(e) * cw, y: y + off[e - 1] + 0.5))
            p.move(to: pts[0])
            for k in 1..<(pts.count - 1) {
                let a = pts[k], b = pts[k + 1]
                p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
            }
            p.addLine(to: pts[pts.count - 1])
            var i = e - 1
            while i >= c { p.addLine(to: CGPoint(x: cx(i), y: y + off[i] + 0.5)); i -= 1 }
            p.closeSubpath()
            c = e
        }
        layer.path = p
        layer.shadowPath = p
        dirty = false
    }

    var totalArea: CGFloat { h.reduce(0, +) * Surface.colW }
}

// MARK: - Частица

struct Flake {
    var x: CGFloat = 0, y: CGFloat = 0, vx: CGFloat = 0, vy: CGFloat = 0
    var r: CGFloat = 2, depth: CGFloat = 1, fall: CGFloat = 40
    var phase: CGFloat = 0, freq: CGFloat = 1, amp: CGFloat = 10
    var ambient = false, active = false
    var noLand: CGFloat = 0
}

struct WinInfo { let id: CGWindowID; let rect: CGRect }

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Снег на одном экране

final class SnowScreen: NSObject {
    let screen: NSScreen
    let window: NSWindow
    let root = CALayer(), capsLayer = CALayer(), flakesLayer = CALayer()
    let size: CGSize
    let scale: CGFloat
    var flakes: [Flake] = []
    var layers: [CALayer] = []
    var freeList: [Int] = []
    var ambientCount = 0
    let maxParticles = 2600
    var surfaces: [String: Surface] = [:]
    var dormant: [CGWindowID: (rect: CGRect, h: [CGFloat])] = [:]
    var t: CGFloat = 0
    var lastTS: CFTimeInterval = 0
    var lastMouse: CGPoint?
    var mouseV = CGPoint.zero
    var link: AnyObject?
    var timer: Timer?
    var spills: [CGPoint] = []

    // параметры от приложения
    var targetAmbient = 200
    var windBase: CGFloat = 12
    var running = false
    var fullscreenPaused = false
    var idle = false
    var dockDormant: (rect: CGRect, h: [CGFloat])?

    /// Рамка экрана в координатах CGWindowList (y вниз от главного экрана).
    var quartzFrame: CGRect {
        let ph = NSScreen.screens.first?.frame.height ?? size.height
        return CGRect(x: screen.frame.minX, y: ph - screen.frame.maxY, width: size.width, height: size.height)
    }

    /// Полноэкранное приложение: замораживаем всё (0% CPU), сугробы остаются в памяти как есть.
    func setFullscreen(_ on: Bool) {
        guard running, on != fullscreenPaused else { return }
        fullscreenPaused = on
        if on {
            stopClock()
            window.alphaValue = 0
        } else {
            window.alphaValue = 1
            lastTS = 0
            lastMouse = nil
            startClock()
        }
    }

    /// Когда ничего не движется (снег не идёт), снижаем частоту кадров до 15.
    func setIdle(_ v: Bool) {
        guard v != idle else { return }
        idle = v
        if #available(macOS 14.0, *), let l = link as? CADisplayLink {
            let fps: Float = v ? 15 : (Prefs.eco ? 30 : 60)
            l.preferredFrameRateRange = CAFrameRateRange(minimum: min(15, fps), maximum: fps, preferred: fps)
        }
    }

    init(screen: NSScreen) {
        self.screen = screen
        size = screen.frame.size
        scale = screen.backingScaleFactor
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.setFrame(screen.frame, display: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // Перевёрнутый (y вниз) layer-backed view: AppKit сам правильно переворачивает его слой.
        let view = FlippedView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        window.contentView = view
        let host = view.layer!
        root.frame = view.bounds
        root.contentsScale = scale
        host.addSublayer(root)
        for l in [capsLayer, flakesLayer] { l.frame = view.bounds; l.contentsScale = scale; root.addSublayer(l) }
        setLevel()
    }

    func setLevel() {
        if Prefs.behind {
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        } else {
            window.level = .statusBar   // выше Дока и меню, но ниже всплывающих меню
        }
    }

    func start() {
        guard !running else { return }
        running = true
        window.orderFrontRegardless()
        lastTS = 0
        if ambientCount == 0 {
            // сразу заполняем экран, чтобы снег не «начинался» с нуля
            for _ in 0..<targetAmbient { spawnAmbient(anywhere: true) }
        }
        startClock()
    }

    func startClock() {
        stopClock()
        idle = false
        let eco = Prefs.eco
        if #available(macOS 14.0, *), let v = window.contentView {
            let l = v.displayLink(target: self, selector: #selector(tick(_:)))
            let fps: Float = eco ? 30 : 60
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: fps, preferred: fps)
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            let tm = Timer(timeInterval: eco ? 1.0 / 30 : 1.0 / 60, repeats: true) { [weak self] _ in
                self?.step(now: CACurrentMediaTime())
            }
            RunLoop.main.add(tm, forMode: .common)
            timer = tm
        }
    }

    func stopClock() {
        if #available(macOS 14.0, *), let l = link as? CADisplayLink { l.invalidate() }
        link = nil
        timer?.invalidate(); timer = nil
    }

    func stop() {
        running = false
        fullscreenPaused = false
        window.alphaValue = 1
        stopClock()
        window.orderOut(nil)
    }

    func teardown() {
        stop()
        window.close()
    }

    @available(macOS 14.0, *)
    @objc func tick(_ l: CADisplayLink) { step(now: l.timestamp) }

    // MARK: частицы

    func alloc() -> Int? {
        if let i = freeList.popLast() { return i }
        guard flakes.count < maxParticles else { return nil }
        flakes.append(Flake())
        let l = CALayer()
        l.contents = crispFlake
        l.contentsScale = scale
        flakesLayer.addSublayer(l)
        layers.append(l)
        return flakes.count - 1
    }

    func kill(_ i: Int) {
        if flakes[i].ambient { ambientCount -= 1 }
        flakes[i].active = false
        flakes[i].ambient = false
        layers[i].isHidden = true
        freeList.append(i)
    }

    func styleLayer(_ i: Int) {
        let f = flakes[i], l = layers[i]
        l.bounds = CGRect(x: 0, y: 0, width: f.r * 2, height: f.r * 2)
        l.contents = f.depth > 1.1 ? softFlake : crispFlake
        l.opacity = Float(min(1, 0.4 + 0.55 * f.depth))
        l.position = CGPoint(x: f.x, y: f.y)
        l.isHidden = false
    }

    func initAmbient(_ i: Int, anywhere: Bool) {
        var f = Flake()
        f.depth = rnd(0.35, 1.25)
        f.r = 0.6 + f.depth * 1.9 + (frand() < 0.04 ? rnd(0.5, 1.5) : 0)
        f.fall = 16 + f.depth * 52 + rnd(-6, 6)
        f.amp = rnd(4, 18) * f.depth
        f.freq = rnd(0.4, 1.5)
        f.phase = rnd(0, 6.28)
        f.x = rnd(-20, size.width + 20)
        f.y = anywhere ? rnd(-20, size.height) : rnd(-40, -6)
        f.vx = windBase * f.depth
        f.vy = f.fall
        f.ambient = true
        f.active = true
        flakes[i] = f
        styleLayer(i)
    }

    func spawnAmbient(anywhere: Bool) {
        guard let i = alloc() else { return }
        initAmbient(i, anywhere: anywhere)
        ambientCount += 1
    }

    func spawnDebris(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, r: CGFloat, noLand: CGFloat) {
        guard let i = alloc() else { return }
        var f = Flake()
        f.depth = 1
        f.r = r
        f.fall = rnd(45, 70)
        f.amp = rnd(3, 10)
        f.freq = rnd(0.5, 1.5)
        f.phase = rnd(0, 6.28)
        f.x = x; f.y = y; f.vx = vx; f.vy = vy
        f.noLand = t + noLand
        f.active = true
        f.ambient = false
        flakes[i] = f
        styleLayer(i)
        layers[i].opacity = 0.95
    }

    /// Снег с поверхности осыпается (окно сдвинули, закрыли, «стряхнуть»).
    func crumble(_ s: Surface, vx: CGFloat = 0) {
        let total = s.totalArea
        if total < 2 { return }
        let chunk = max(5, total / 320)
        var acc: CGFloat = 0
        for c in 0..<s.cols where s.h[c] > 0.2 && s.vis[c] {
            acc += s.h[c] * Surface.colW
            while acc >= chunk {
                acc -= chunk
                let r = min(3.2, max(1, sqrt(chunk / .pi)))
                spawnDebris(x: s.cx(c) + rnd(-1, 1), y: s.top(c) + rnd(0, s.h[c]),
                            vx: vx + rnd(-25, 25), vy: rnd(-30, 30), r: r * rnd(0.7, 1.1), noLand: 0.25)
            }
        }
    }

    // MARK: окна и Док

    func update(windows: [WinInfo], dockAX: CGRect?, dockEstWidth: CGFloat, allIDs: (() -> Set<CGWindowID>)) {
        let primaryH = NSScreen.screens.first?.frame.height ?? size.height
        let fr = screen.frame
        let qx = fr.minX, qy = primaryH - fr.maxY
        let menuBottom = fr.maxY - screen.visibleFrame.maxY
        var seen = Set<String>()
        let local = windows.map { $0.rect.offsetBy(dx: -qx, dy: -qy) }

        if Prefs.onWindows {
            for (i, w) in windows.enumerated() {
                let r = local[i]
                guard r.maxX > 0, r.minX < size.width, r.minY > menuBottom + 2, r.minY < size.height - 30 else { continue }
                let key = "w\(w.id)"
                var s = surfaces[key]
                if let ex = s, !rectsEqual(ex.rect, r) {
                    let dx = r.minX - ex.rect.minX
                    crumble(ex, vx: max(-300, min(300, dx * 8)))
                    ex.layer.removeFromSuperlayer()
                    s = nil
                }
                if s == nil {
                    let ns = Surface(rect: r, corner: 10, maxH: 11, parent: capsLayer, scale: scale)
                    if let d = dormant[w.id], rectsEqual(d.rect, r), d.h.count == ns.cols {
                        ns.h = d.h; ns.settle = 2
                    }
                    dormant[w.id] = nil
                    surfaces[key] = ns
                    s = ns
                }
                guard let surf = s else { continue }
                seen.insert(key)
                // какие участки верхней кромки перекрыты окнами спереди
                let py = r.minY - 3
                var cover: [(CGFloat, CGFloat)] = []
                for j in 0..<i {
                    let o = local[j]
                    if o.minY <= py && o.maxY >= py && o.maxX > r.minX && o.minX < r.maxX { cover.append((o.minX, o.maxX)) }
                }
                var changed = false
                for c in 0..<surf.cols {
                    let x = surf.cx(c)
                    var v = x >= 0 && x < size.width
                    if v { for (a, b) in cover where x >= a && x <= b { v = false; break } }
                    if surf.vis[c] != v { surf.vis[c] = v; changed = true }
                }
                if changed { surf.dirty = true }
            }
        }

        // Док (только нижний)
        let dockH = screen.visibleFrame.minY - fr.minY
        if Prefs.onDock && dockH > 12 {
            var dr: CGRect
            if let ax = dockAX, ax.offsetBy(dx: -qx, dy: -qy).intersects(CGRect(origin: .zero, size: size)) {
                dr = ax.offsetBy(dx: -qx, dy: -qy)
            } else {
                let w = min(size.width - 8, dockEstWidth)
                dr = CGRect(x: (size.width - w) / 2, y: size.height - dockH + 5, width: w, height: dockH - 5)
            }
            dr = dr.integral
            if let ex = surfaces["dock"], !rectsEqual(ex.rect, dr) {
                crumble(ex); ex.layer.removeFromSuperlayer(); surfaces["dock"] = nil
            }
            if surfaces["dock"] == nil {
                let ns = Surface(rect: dr, corner: 16, maxH: 10, parent: capsLayer, scale: scale)
                if let d = dockDormant, rectsEqual(d.rect, dr), d.h.count == ns.cols { ns.h = d.h; ns.settle = 2 }
                dockDormant = nil
                surfaces["dock"] = ns
            }
            seen.insert("dock")
        }

        // исчезнувшие поверхности
        let gone = surfaces.keys.filter { !seen.contains($0) }
        if !gone.isEmpty {
            let alive = allIDs()
            for key in gone {
                guard let s = surfaces[key] else { continue }
                if key == "dock" && Prefs.onDock {
                    dockDormant = (s.rect, s.h)
                } else if key.hasPrefix("w"), let id = CGWindowID(key.dropFirst()), alive.contains(id), Prefs.onWindows {
                    // свернули или ушло на другой рабочий стол — снег сохраняем
                    if s.totalArea > 1 { dormant[id] = (s.rect, s.h) }
                    if dormant.count > 60 { dormant.removeAll() }
                } else {
                    crumble(s)
                }
                s.layer.removeFromSuperlayer()
                surfaces[key] = nil
            }
        }
    }

    func rectsEqual(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.6 && abs(a.minY - b.minY) < 0.6 && abs(a.width - b.width) < 0.6
    }

    func shakeAll() {
        for s in surfaces.values {
            crumble(s)
            for c in 0..<s.cols { s.h[c] = 0 }
            s.dirty = true
        }
        dormant.removeAll()
    }

    func clearAllSurfaces() {
        for s in surfaces.values { s.layer.removeFromSuperlayer() }
        surfaces.removeAll()
    }

    // MARK: кадр

    func step(now: CFTimeInterval) {
        var dt = CGFloat(lastTS == 0 ? 1.0 / 60 : now - lastTS)
        lastTS = now
        dt = max(0.001, min(dt, 1.0 / 20))
        t += dt

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // ветер с порывами
        let wind = windBase * (0.65 + 0.35 * sin(t * 0.071)) + windBase * 0.45 * sin(t * 0.23 + 1.3) + 4 * sin(t * 0.5)

        // мышь
        let m = NSEvent.mouseLocation
        let fr = screen.frame
        let mp = CGPoint(x: m.x - fr.minX, y: fr.maxY - m.y)
        let mouseHere = fr.insetBy(dx: -40, dy: -40).contains(m)
        let prevMouse = lastMouse ?? mp
        if let lm = lastMouse {
            let v = CGPoint(x: (mp.x - lm.x) / dt, y: (mp.y - lm.y) / dt)
            mouseV = CGPoint(x: mouseV.x * 0.4 + v.x * 0.6, y: mouseV.y * 0.4 + v.y * 0.6)
        }
        lastMouse = mp
        let speed = hypot(mouseV.x, mouseV.y)

        // количество фоновых снежинок
        if ambientCount < targetAmbient {
            for _ in 0..<min(6, targetAmbient - ambientCount) { spawnAmbient(anywhere: false) }
        } else if ambientCount > targetAmbient {
            var extra = ambientCount - targetAmbient
            for i in 0..<flakes.count where extra > 0 && flakes[i].ambient && flakes[i].active {
                flakes[i].ambient = false; ambientCount -= 1; extra -= 1
            }
        }

        // смахивание снега мышкой
        // идём по всему отрезку, который курсор прошёл за кадр, чтобы быстрый взмах не «перепрыгивал» снег
        if mouseHere && speed > 15 {
            let dist = hypot(mp.x - prevMouse.x, mp.y - prevMouse.y)
            let n = max(1, min(24, Int(ceil(dist / 10))))
            for s in surfaces.values {
                for k in 1...n {
                    let u = CGFloat(k) / CGFloat(n)
                    sweep(s, m: CGPoint(x: prevMouse.x + (mp.x - prevMouse.x) * u,
                                        y: prevMouse.y + (mp.y - prevMouse.y) * u), speed: speed)
                }
            }
        }

        let surfs = Array(surfaces.values)
        let W = size.width, H = size.height
        let k = min(1, dt * 1.6)
        let kd = min(1, dt * 1.0)   // поднятый снег дольше летит по дуге
        let pushR: CGFloat = 80
        let push = mouseHere && speed > 40
        let mk = min(1, dt * 7)

        for i in 0..<flakes.count where flakes[i].active {
            var f = flakes[i]
            let tvx = wind * f.depth + cos(t * f.freq + f.phase) * f.amp
            let kk = f.ambient ? k : kd
            f.vx += (tvx - f.vx) * kk
            f.vy += (f.fall - f.vy) * kk
            if push {
                let dx = f.x - mp.x, dy = f.y - mp.y
                let d2 = dx * dx + dy * dy
                if d2 < pushR * pushR {
                    let fall = 1 - sqrt(d2) / pushR
                    let ff = fall * mk * f.depth
                    f.vx += (mouseV.x * 0.6 - f.vx) * ff
                    f.vy += (mouseV.y * 0.6 - f.vy) * ff
                }
            }
            let py = f.y
            f.x += f.vx * dt
            f.y += f.vy * dt

            var dead = false
            if f.x < -25 { if f.ambient { f.x += W + 50 } else { dead = true } }
            else if f.x > W + 25 { if f.ambient { f.x -= W + 50 } else { dead = true } }
            if f.y > H + 8 || f.y < -400 { dead = true }

            // приземление
            if !dead && f.vy > 0 && f.depth > 0.5 && t >= f.noLand {
                for s in surfs {
                    guard f.x >= s.x0, let c = s.col(f.x), s.vis[c] else { continue }
                    let top = s.top(c)
                    if py <= top + 0.5 && f.y >= top - 0.5 {
                        s.deposit(c, f.r * f.r * 2.0)
                        dead = true
                        break
                    }
                }
            }

            if dead {
                if f.ambient {
                    flakes[i] = f
                    initAmbient(i, anywhere: false)
                } else {
                    flakes[i] = f
                    kill(i)
                }
                continue
            }
            flakes[i] = f
            layers[i].position = CGPoint(x: f.x, y: f.y)
        }

        // осыпание и перерисовка сугробов
        spills.removeAll(keepingCapacity: true)
        for s in surfs {
            s.relax(&spills)
            if s.dirty { s.rebuild() }
        }
        for p in spills {
            spawnDebris(x: p.x, y: p.y, vx: (p.x < W / 2 ? -1 : 1) * rnd(0, 12), vy: rnd(5, 25), r: rnd(1, 1.8), noLand: 0.4)
        }
        let busy = freeList.count < flakes.count || ambientCount < targetAmbient || speed > 15 || surfs.contains { $0.settle > 0 }
        setIdle(!busy)

        CATransaction.commit()
    }

    func sweep(_ s: Surface, m: CGPoint, speed: CGFloat) {
        let R: CGFloat = 30
        guard m.x > s.x0 - R, m.x < s.x0 + s.rect.width + R, m.y > s.y - s.maxH - R, m.y < s.y + 26 else { return }
        guard let c0 = s.col(max(s.x0, m.x - R)), let c1 = s.col(min(s.x0 + s.rect.width - 0.01, m.x + R)) else { return }
        // даже медленное движение сгребает снег, быстрое — сметает начисто
        let power = min(1, 0.45 + speed / 300)
        var acc: CGFloat = 0
        var spawned = 0
        let gentle = speed < 150   // медленно — снег просто осыпается, быстро — взлетает
        for c in c0...c1 where s.vis[c] && s.h[c] > 0.05 {
            let xc = s.cx(c)
            let top = s.top(c), base = s.y + s.off[c]
            let dx = abs(xc - m.x)
            let dy: CGFloat = m.y < top ? top - m.y : (m.y > base ? m.y - base : 0)
            let d = hypot(dx, dy)
            if d > R { continue }
            // в ядре кисти снег убирается полностью, к краю — плавно меньше
            let f = min(1, (1 - d / R) * 2.2) * power
            let rem = s.h[c] * f
            let yTop = top
            s.h[c] -= rem
            acc += rem * Surface.colW
            while acc > 3 && spawned < 90 {
                acc -= 3
                spawned += 1
                if gentle {
                    spawnDebris(x: xc + rnd(-1, 1), y: yTop + rnd(0, rem),
                                vx: mouseV.x * rnd(0.3, 0.8) + rnd(-25, 25),
                                vy: -rnd(20, 90),
                                r: rnd(0.8, 1.9), noLand: rnd(0.8, 1.4))
                } else {
                    spawnDebris(x: xc + rnd(-1, 1), y: yTop + rnd(0, rem),
                                vx: mouseV.x * rnd(0.4, 1.1) + rnd(-70, 70),
                                vy: min(mouseV.y * rnd(0.3, 0.8), 0) - rnd(120, 380),
                                r: rnd(0.8, 2.2), noLand: rnd(1.0, 1.8))
                }
            }
        }
        if spawned > 0 || acc > 0 { s.dirty = true; s.settle = max(s.settle, 30) }
    }
}

// MARK: - Приложение

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var screens: [SnowScreen] = []
    var statusItem: NSStatusItem!
    var pollTimer: Timer?
    var pollCount = 0
    var dockAX: CGRect?
    var dockEstWidth: CGFloat = 600
    let myPID = ProcessInfo.processInfo.processIdentifier
    let weather = WeatherSync()

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            let img = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Snowdrift")
            img?.isTemplate = true
            b.image = img
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let wsc = NSWorkspace.shared.notificationCenter
        wsc.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        wsc.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        weather.onUpdate = { [weak self] in self?.applyParams() }
        if Prefs.weather { weather.start() }
        rebuildScreens()
        // один раз просим доступ, чтобы сугроб лёг точно по Доку
        if !AXIsProcessTrusted() && !Prefs.b("askedAX", false) {
            Prefs.d.set(true, forKey: "askedAX")
            askAX()
        }
        refreshDock()
        if Prefs.enabled { startAll() }
    }

    @objc func spaceChanged() {
        guard pollTimer != nil else { return }
        poll()
        // окна нового пространства появляются в списке с небольшой задержкой
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in if self?.pollTimer != nil { self?.poll() } }
    }

    // MARK: экраны

    @objc func screensChanged() {
        rebuildScreens()
        if Prefs.enabled { startAll() }
    }

    func rebuildScreens() {
        for s in screens { s.teardown() }
        screens = NSScreen.screens.map { SnowScreen(screen: $0) }
        applyParams()
    }

    func applyParams() {
        let base: [CGFloat] = [70, 190, 520]
        let winds: [CGFloat] = [0, 14, 55]
        var inten = Prefs.intensity, wind = Prefs.wind, falling = true
        if Prefs.weather {
            // по погоде: снег идёт, только если он идёт на улице; иначе ждём (сугробы остаются)
            if let w = weather.now, w.snowing { inten = w.intensity; wind = w.wind } else { falling = false }
        }
        for s in screens {
            let area = s.size.width * s.size.height / (1512 * 982)
            s.targetAmbient = falling ? Int(base[max(0, min(2, inten))] * max(0.5, area)) : 0
            s.windBase = winds[max(0, min(2, wind))]
        }
    }

    func startAll() {
        for s in screens { s.setLevel(); s.start() }
        pollTimer?.invalidate()
        let tm = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(tm, forMode: .common)
        pollTimer = tm
        poll()
    }

    func stopAll() {
        pollTimer?.invalidate(); pollTimer = nil
        for s in screens { s.stop() }
    }

    // MARK: опрос окон

    func poll() {
        pollCount += 1
        if pollCount % 20 == 0 { refreshDock() }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        var wins: [WinInfo] = []
        wins.reserveCapacity(list.count)
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != myPID,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd) else { continue }
            let alpha = w[kCGWindowAlpha as String] as? CGFloat ?? 1
            guard alpha > 0.05, r.width >= 100, r.height >= 50 else { continue }
            wins.append(WinInfo(id: id, rect: r))
        }
        var cached: Set<CGWindowID>?
        let allIDs: () -> Set<CGWindowID> = {
            if let c = cached { return c }
            var s = Set<CGWindowID>()
            if let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
                for w in all { if let id = w[kCGWindowNumber as String] as? CGWindowID { s.insert(id) } }
            }
            cached = s
            return s
        }
        for s in screens where s.running {
            let q = s.quartzFrame
            let fs = wins.contains {
                abs($0.rect.minX - q.minX) < 1 && abs($0.rect.minY - q.minY) < 1 &&
                $0.rect.width >= q.width - 1 && $0.rect.height >= q.height - 1
            }
            s.setFullscreen(fs)
            if !fs { s.update(windows: wins, dockAX: dockAX, dockEstWidth: dockEstWidth, allIDs: allIDs) }
        }
    }

    func refreshDock() {
        dockAX = axDockFrame()
        dockEstWidth = estimateDockWidth()
    }

    /// Точная рамка Дока через Accessibility (если выдан доступ).
    func axDockFrame() -> CGRect? {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var ch: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &ch) == .success,
              let arr = ch as? [AXUIElement] else { return nil }
        for el in arr {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &role)
            guard (role as? String) == "AXList" else { continue }
            var pv: CFTypeRef?, sv: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &pv) == .success,
                  AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sv) == .success,
                  let pp = pv, let ss = sv else { continue }
            var p = CGPoint.zero, s = CGSize.zero
            AXValueGetValue(pp as! AXValue, .cgPoint, &p)
            AXValueGetValue(ss as! AXValue, .cgSize, &s)
            if s.width > s.height { return CGRect(origin: p, size: s) }
        }
        return nil
    }

    /// Без Accessibility — оцениваем ширину Дока по его настройкам.
    func estimateDockWidth() -> CGFloat {
        func pref(_ k: String) -> Any? { CFPreferencesCopyAppValue(k as CFString, "com.apple.dock" as CFString) }
        var tile = (pref("tilesize") as? NSNumber)?.doubleValue ?? 48
        if tile < 16 { tile = 48 }
        let apps = pref("persistent-apps") as? [[String: Any]] ?? []
        let others = (pref("persistent-others") as? [Any])?.count ?? 0
        let recentsOn = (pref("show-recents") as? Bool) ?? true
        let recents = min(3, (pref("recent-apps") as? [Any])?.count ?? 0)
        let pinned = Set(apps.compactMap { (($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String) })
        let extraRunning = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" && !pinned.contains($0.bundleIdentifier ?? "")
        }.count
        let extra = recentsOn ? max(extraRunning, recents) : extraRunning
        var seps = 1
        if recentsOn && extra > 0 { seps += 1 }
        let count = 1 + apps.count + extra + others + 1
        return CGFloat(count) * CGFloat(tile) + CGFloat(seps) * CGFloat(tile) * 0.3 + CGFloat(tile) * 0.25
    }

    // MARK: меню

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ sel: Selector, on: Bool = false, tag: Int = 0, key: String = "") -> NSMenuItem {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            it.target = self; it.state = on ? .on : .off; it.tag = tag
            return it
        }
        menu.addItem(item(Prefs.enabled ? L("Снег идёт", "Snow is on") : L("Снег выключен", "Snow is off"), #selector(toggleEnabled), on: Prefs.enabled, key: "s"))
        menu.addItem(.separator())

        menu.addItem(item(L("Поверх окон", "Over windows"), #selector(setMode(_:)), on: !Prefs.behind, tag: 0))
        menu.addItem(item(L("На фоне, за окнами", "Behind windows"), #selector(setMode(_:)), on: Prefs.behind, tag: 1))
        menu.addItem(.separator())

        menu.addItem(item(L("Снег по погоде", "Follow real weather"), #selector(toggleWeather), on: Prefs.weather))
        if Prefs.weather {
            let st = NSMenuItem(title: "   " + weather.statusText, action: nil, keyEquivalent: "")
            st.isEnabled = false
            menu.addItem(st)
            menu.addItem(item(L("   Указать город…", "   Set city…"), #selector(askCity)))
            if Prefs.d.string(forKey: "cityName") != nil {
                menu.addItem(item(L("   Брать город по геопозиции", "   Use my location"), #selector(useLocation)))
            }
        }
        menu.addItem(.separator())

        let manual = !Prefs.weather   // при погоде сила и ветер берутся с улицы
        let inten = NSMenu()
        for (i, t) in [L("Лёгкий", "Light"), L("Обычный", "Normal"), L("Метель", "Blizzard")].enumerated() {
            inten.addItem(item(t, #selector(setIntensity(_:)), on: Prefs.intensity == i, tag: i))
        }
        let ii = NSMenuItem(title: manual ? L("Сила снегопада", "Snowfall") : L("Сила снегопада (по погоде)", "Snowfall (from weather)"), action: nil, keyEquivalent: ""); ii.submenu = inten
        if !manual { for x in inten.items { x.action = nil } }
        menu.addItem(ii)

        let wind = NSMenu()
        for (i, t) in [L("Штиль", "Calm"), L("Лёгкий ветерок", "Breeze"), L("Сильный ветер", "Strong wind")].enumerated() {
            wind.addItem(item(t, #selector(setWind(_:)), on: Prefs.wind == i, tag: i))
        }
        let wi = NSMenuItem(title: manual ? L("Ветер", "Wind") : L("Ветер (по погоде)", "Wind (from weather)"), action: nil, keyEquivalent: ""); wi.submenu = wind
        if !manual { for x in wind.items { x.action = nil } }
        menu.addItem(wi)

        menu.addItem(item(L("Сугробы на окнах", "Pile up on windows"), #selector(toggleWindows), on: Prefs.onWindows))
        menu.addItem(item(L("Сугробы на Доке", "Pile up on the Dock"), #selector(toggleDock), on: Prefs.onDock))
        menu.addItem(item(L("Стряхнуть весь снег", "Shake off all snow"), #selector(shake), key: "k"))
        menu.addItem(.separator())

        menu.addItem(item(L("Экономия энергии (30 к/с)", "Energy saver (30 fps)"), #selector(toggleEco), on: Prefs.eco))
        if !AXIsProcessTrusted() {
            menu.addItem(item(L("Точный размер Дока…", "Precise Dock size…"), #selector(askAX)))
        }
        if #available(macOS 13.0, *) {
            menu.addItem(item(L("Запускать при входе", "Launch at login"), #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled))
        }
        menu.addItem(.separator())
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        menu.addItem(item(L("О Snowdrift", "About Snowdrift") + " \(ver)", #selector(about)))
        menu.addItem(item(L("Удалить Snowdrift…", "Uninstall Snowdrift…"), #selector(uninstall)))
        menu.addItem(item(L("Выйти", "Quit"), #selector(quit), key: "q"))
    }

    @objc func toggleEnabled() {
        Prefs.enabled.toggle()
        Prefs.enabled ? startAll() : stopAll()
    }
    @objc func setMode(_ s: NSMenuItem) {
        Prefs.behind = s.tag == 1
        for sc in screens { sc.setLevel() }
        poll()
    }
    @objc func setIntensity(_ s: NSMenuItem) { Prefs.intensity = s.tag; applyParams() }
    @objc func setWind(_ s: NSMenuItem) { Prefs.wind = s.tag; applyParams() }
    @objc func toggleWindows() { Prefs.onWindows.toggle(); if !Prefs.onWindows { poll() } }
    @objc func toggleDock() { Prefs.onDock.toggle(); poll() }
    @objc func toggleWeather() {
        Prefs.weather.toggle()
        Prefs.weather ? weather.start() : weather.stop()
        applyParams()
    }
    @objc func askCity() {
        let a = NSAlert()
        a.messageText = L("Город для погоды", "City for weather")
        a.informativeText = L("Например: Москва, Санкт-Петербург, Новосибирск", "For example: London, New York, Berlin")
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        tf.stringValue = Prefs.d.string(forKey: "cityName") ?? ""
        a.accessoryView = tf
        a.addButton(withTitle: L("Сохранить", "Save"))
        a.addButton(withTitle: L("Отмена", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        a.window.initialFirstResponder = tf
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let name = tf.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        weather.setCity(name) { [weak self] ok in
            if !ok {
                let e = NSAlert()
                e.messageText = L("Город «\(name)» не найден", "City “\(name)” not found")
                e.runModal()
            }
            self?.applyParams()
        }
    }
    @objc func useLocation() {
        weather.clearCity()
        applyParams()
    }
    @objc func shake() { for s in screens { s.shakeAll() } }
    @objc func toggleEco() {
        Prefs.eco.toggle()
        for s in screens where s.running { s.startClock() }
    }
    @objc func askAX() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }
    @objc func toggleLogin() {
        if #available(macOS 13.0, *) {
            let svc = SMAppService.mainApp
            do {
                if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
            } catch {
                let a = NSAlert()
                a.messageText = L("Не получилось изменить автозапуск", "Couldn't change launch at login")
                a.informativeText = L("Переместите Snowdrift в папку «Программы» и попробуйте ещё раз.", "Move Snowdrift to the Applications folder and try again.") + "\n\(error.localizedDescription)"
                a.runModal()
            }
        }
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func about() { NSWorkspace.shared.open(siteURL) }

    /// Полное удаление: автозапуск, настройки и само приложение (в Корзину).
    @objc func uninstall() {
        let a = NSAlert()
        a.messageText = L("Удалить Snowdrift?", "Uninstall Snowdrift?")
        a.informativeText = L("Приложение уйдёт в Корзину, автозапуск и настройки будут удалены.",
                              "The app will be moved to the Trash; launch-at-login and settings will be removed.")
        a.addButton(withTitle: L("Удалить", "Uninstall"))
        a.addButton(withTitle: L("Отмена", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        stopAll()
        if #available(macOS 13.0, *) { try? SMAppService.mainApp.unregister() }
        if let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
            UserDefaults.standard.synchronize()
            let plist = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Preferences/\(id).plist")
            try? FileManager.default.removeItem(at: plist)
        }
        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
