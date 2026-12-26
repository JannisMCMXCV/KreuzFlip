import CoreMotion
import QuartzCore
import simd
import SwiftUI
import UIKit

/// The board fills the whole screen behind the UI
/// so that swipes can also start outside the matrix.
struct BoardView: UIViewRepresentable {
    let store: GameStore
    let boardID: Int
    let rect: CGRect        // position of the matrix in window coordinates
    let theme: Int
    let active: Bool

    func makeUIView(context: Context) -> BoardUIView {
        BoardUIView(store: store)
    }

    func updateUIView(_ view: BoardUIView, context: Context) {
        view.apply(boardID: boardID, rect: rect, theme: theme, active: active)
    }
}

private let holdTime = 0.5
/// From this radius on a touch counts as an area (measured: fingertip 24, flat finger 145, edge of hand 205).
private let broadRadius: CGFloat = 55
private let lag = 0.028
private let dwell = 0.33      // length of the detent, in tiles
private let magnet = 0.88

/// Finger travel in tiles -> angle in degrees, with a detent after every half turn.
private func detent(_ u: Double) -> Double {
    let a = abs(u)
    let k = floor(a / (1 + dwell))
    let r = a - k * (1 + dwell)
    let turns = k + (r < magnet ? r : 1)
    return (u < 0 ? -turns : turns) * 180
}

/// The faster the flick, the more half turns, always an odd number.
private func spins(_ speed: Double) -> Int {
    speed < 1700 ? 1 : speed < 2400 ? 3 : speed < 3200 ? 5 : 7
}

private enum Axis3D { case x, y, diagonal }

private struct Tween {
    let from: Double
    let start: Double
    let duration: Double
    // Until its start a tile keeps following the finger's travel instead of standing still.
    var follow: Drag? = nil
    var released = 0.0
    var trail = 0.0       // how far behind the finger on release
    var wait = 0.0        // time until it starts
    var turned = 0.0      // rotation already accounted for
}

private final class Tile {
    var angle = 0.0
    var previous = 0.0
    var pulse = -1e9
    var lead = false
    var axis = Axis3D.y
    var tween: Tween?
}

private final class Drag {
    var start: CGPoint
    let began: Double
    var trace: [(time: Double, point: CGPoint)]
    var lines: [Int] = []
    var horizontal = false
    var lead = 0
    var origin: CGFloat = 0
    var pitch: CGFloat = 1
    var history: [(time: Double, angle: Double)] = []
    var angle = 0.0
    var dead = false
    var radius: CGFloat = 0
    var startedBroad = false
    // Resting point of an area: the swipe direction is only measured from here.
    var anchor = CGPoint.zero
    var anchorRadius: CGFloat = 0
    var anchorTime = 0.0

    init(start: CGPoint, time: Double) {
        self.start = start
        began = time
        trace = [(time, start)]
    }

    /// The finger's angle at an earlier moment (for the domino cascade).
    func sample(_ time: Double) -> Double {
        guard let i = history.lastIndex(where: { $0.time <= time }) else { return 0 }
        guard i + 1 < history.count else { return history[i].angle }
        let p = history[i], q = history[i + 1]
        return p.angle + (q.angle - p.angle) * (time - p.time) / max(0.0001, q.time - p.time)
    }
}

private struct Hold {
    let touch: ObjectIdentifier
    let row: Int
    let column: Int
    let began: Double
    let point: CGPoint
    var buzzing = false
}

/// How far the device is currently tilted, -1...1 per direction.
/// The neutral position slowly follows, so any way of holding it becomes neutral after a while.
private final class TiltSensor {
    private(set) var value = SIMD2<Float>(0, 0)
    private let motion = CMMotionManager()
    private var rest: SIMD2<Double>?
    private var smooth = SIMD2<Double>(0, 0)
    private var last = 0.0

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        rest = nil
        motion.deviceMotionUpdateInterval = 1.0 / 30    // enough, and easy on the battery
        motion.startDeviceMotionUpdates()
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
    }

    func update() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            value = SIMD2(0, 0)
            return
        }
        guard let data = motion.deviceMotion, data.timestamp != last else { return }
        last = data.timestamp
        let now = SIMD2(data.gravity.x, data.gravity.y)
        var base = rest ?? now
        base += (now - base) * 0.015
        rest = base
        let target = simd_clamp((now - base) / 0.17, SIMD2(-1, -1), SIMD2(1, 1))   // full tilt from about 10°
        smooth += (target - smooth) * 0.3
        let next = SIMD2<Float>(Float(smooth.x), Float(smooth.y))
        // Don't redraw for sensor noise: only for a noticeable change.
        if abs(next.x - value.x) > 0.02 || abs(next.y - value.y) > 0.02 { value = next }
    }
}

final class BoardUIView: UIView {
    private let store: GameStore
    private var boardID = -1
    private var windowRect = CGRect.zero
    private var theme = -1
    private var n = 2
    private var tiles: [Tile] = []
    private let renderer = TileRenderer()
    private var drawn: [TileInstance] = []    // last state that was drawn
    private let tilt = TiltSensor()
    private var drags: [ObjectIdentifier: Drag] = [:]
    private var hold: Hold?
    private var link: CADisplayLink?
    private var winPending = false
    private var winAt: Double?
    private var lastWin = -1
    private let ring = CALayer()
    private let core = CAGradientLayer()      // glowing core
    private let rays = CALayer()              // rotates all rays together
    private var beams: [(layer: CAGradientLayer, angle: CGFloat, length: CGFloat, speed: Double, phase: Double)] = []

    init(store: GameStore) {
        self.store = store
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        layer.addSublayer(renderer.layer)
        setUpGlow()
        ring.zPosition = 1000
        ring.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Glowing circle with rays, built from gradients only, so there is no hard edge at all.
    private func setUpGlow() {
        func light(_ alpha: CGFloat) -> CGColor {
            UIColor(white: 1, alpha: alpha).cgColor
        }

        // Each ray is an elongated spot of light starting at the center.
        for _ in 0..<16 {
            let beam = CAGradientLayer()
            beam.type = .radial
            beam.startPoint = CGPoint(x: 0, y: 0.5)
            beam.endPoint = CGPoint(x: 1, y: 1)
            beam.colors = [light(0.95), light(0.6), light(0)]
            beam.locations = [0, 0.45, 1]
            beam.anchorPoint = CGPoint(x: 0, y: 0.5)
            rays.addSublayer(beam)
            beams.append((beam, 0, 0, 0, 0))
        }

        core.type = .radial
        core.startPoint = CGPoint(x: 0.5, y: 0.5)
        core.endPoint = CGPoint(x: 1, y: 1)
        core.colors = [light(0.95), light(0.8), light(0.3), light(0)]
        core.locations = [0, 0.35, 0.65, 1]
        core.frame = CGRect(x: -68, y: -68, width: 136, height: 136)

        ring.addSublayer(rays)
        ring.addSublayer(core)
    }

    /// Re-rolled on every hold: direction, length, width and flicker.
    private func shuffleBeams() {
        let step = 2 * CGFloat.pi / CGFloat(beams.count)
        for i in beams.indices {
            beams[i].angle = step * CGFloat(i) + CGFloat.random(in: -0.4...0.4) * step
            beams[i].length = CGFloat.random(in: 62...150)
            beams[i].speed = Double.random(in: 9...24)
            beams[i].phase = Double.random(in: 0...(2 * Double.pi))
            beams[i].layer.bounds = CGRect(x: 0, y: 0, width: beams[i].length,
                                           height: CGFloat.random(in: 9...20))
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        ring.removeFromSuperlayer()
        window?.layer.addSublayer(ring)      // above the time and moves display
        if window != nil { tilt.start() } else { tilt.stop() }
        if window != nil {
            let l = CADisplayLink(target: self, selector: #selector(step))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderer.layer.frame = bounds
        renderer.layer.contentsScale = traitCollection.displayScale
        CATransaction.commit()
        layoutTiles()
    }

    func apply(boardID: Int, rect: CGRect, theme: Int, active: Bool) {
        if boardID != self.boardID {
            self.boardID = boardID
            build()
        }
        if rect != windowRect || theme != self.theme {
            windowRect = rect
            self.theme = theme
            layoutTiles()
        }
        if isUserInteractionEnabled != active {
            isUserInteractionEnabled = active
            if !active { cancelAll() }
        }
    }

    // MARK: - Setup

    private var boardRect: CGRect { convert(windowRect, from: nil) }
    private var gap: CGFloat { n > 6 ? 4 : (n > 4 ? 6 : 10) }
    private var tileSize: CGFloat { (boardRect.width - CGFloat(n - 1) * gap) / CGFloat(n) }
    private var pitch: CGFloat { tileSize + gap }

    private func build() {
        cancelHold()
        drags.removeAll()
        winPending = false
        winAt = nil
        n = store.size
        tiles = (0..<(n * n)).map { _ in Tile() }
        layoutTiles()
    }

    private func layoutTiles() {
        drawn = []      // position or theme changed: redraw everything
        paint(CACurrentMediaTime())
    }

    // MARK: - Drawing and animation

    private func paint(_ now: Double) {
        // iOS rejects GPU work in the background. Redrawn on return.
        if UIApplication.shared.applicationState == .background {
            drawn = []
            return
        }
        let cells = store.cells
        guard window != nil, windowRect.width > 0, cells.count == tiles.count else { return }
        let size = tileSize, step = pitch, origin = boardRect.origin
        let instances = tiles.enumerated().map { k, t in
            let half = (t.angle / 180).rounded()
            var rest = t.angle - 180 * half
            if abs(rest) <= 0.05 { rest = 0 }
            let color = cells[k] ^ (abs(Int(half)) % 2)
            let q = (now - t.pulse) / 0.17
            let glow = q >= 0 && q < 1 ? sin(Double.pi * q) : 0
            let axis: Float = t.axis == .x ? 0 : (t.axis == .y ? 1 : 2)
            let x = origin.x + CGFloat(k % n) * step + size / 2
            let y = origin.y + CGFloat(k / n) * step + size / 2
            return TileInstance(a: SIMD4(Float(x), Float(y), Float(size), Float(rest * Double.pi / 180)),
                                b: SIMD4(axis, Float(color), Float(glow), Float(theme)),
                                c: SIMD4(tilt.value.x, tilt.value.y, 0, 0))
        }
        if instances == drawn { return }
        if renderer.draw(instances, size: bounds.size, scale: traitCollection.displayScale) {
            drawn = instances
        }
    }

    @objc private func step() {
        let now = CACurrentMediaTime()
        for d in drags.values where !d.lines.isEmpty {
            d.history.append((now, d.angle))
            if d.history.count > 180 { d.history.removeFirst() }
            for line in d.lines {
                for j in 0..<n {
                    tiles[index(line, j, d.horizontal)].angle = d.sample(now - Double(abs(j - d.lead)) * lag)
                }
            }
        }
        for t in tiles {
            guard let w = t.tween else { continue }
            if now < w.start, let d = w.follow, w.wait > 0 {
                let remaining = (w.start - now) / w.wait
                t.angle = d.sample(w.released - w.trail * remaining) - w.turned
                continue
            }
            let p = min(1, max(0, (now - w.start) / w.duration))
            t.angle = w.from * pow(1 - p, 3)
            if p >= 1 {
                t.angle = 0
                t.tween = nil
            }
        }
        var clicked = false
        for t in tiles {      // full 180° reached: click
            let p = t.previous / 180, c = t.angle / 180
            let up = c > p && floor(c + 1e-6) > floor(p + 1e-6)
            let down = c < p && ceil(c - 1e-6) < ceil(p - 1e-6)
            if up || down {
                t.pulse = now
                if t.lead { clicked = true }
            }
            t.previous = t.angle
        }
        if clicked { Haptics.shared.tick() }
        holdStep(now)
        winStep(now)
        tilt.update()
        paint(now)
    }

    private func index(_ line: Int, _ j: Int, _ horizontal: Bool) -> Int {
        horizontal ? line * n + j : j * n + line
    }

    // MARK: - Gestures

    /// Which line(s) does the starting point hit? Exactly in between, it is two.
    private func lines(at position: CGFloat, from origin: CGFloat) -> [Int] {
        let zone = min(9, pitch * 0.15)
        for i in 1..<n where abs(position - (origin + CGFloat(i) * pitch - gap / 2)) <= zone {
            return [i - 1, i]
        }
        guard position >= origin - 4, position <= origin + CGFloat(n - 1) * pitch + tileSize + 4 else { return [] }
        let i = Int(floor((position - origin + gap / 2) / pitch))
        return [max(0, min(n - 1, i))]
    }


    /// Area: all lines whose center lies within the diameter, across the swipe direction.
    private func lines(under position: CGFloat, radius: CGFloat, from origin: CGFloat) -> [Int] {
        (0..<n).filter { abs(position - (origin + CGFloat($0) * pitch + tileSize / 2)) <= radius }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: self)
            let id = ObjectIdentifier(touch)
            let first = drags.isEmpty
            let drag = Drag(start: point, time: touch.timestamp)
            drag.radius = touch.majorRadius
            drag.anchor = point
            drag.anchorRadius = touch.majorRadius
            drag.anchorTime = touch.timestamp
            drags[id] = drag
            if !first {
                cancelHold()
                continue
            }
            let board = boardRect
            if !store.locked && drag.radius <= broadRadius && board.contains(point) {
                let column = Int((point.x - board.minX) / pitch)
                let row = Int((point.y - board.minY) / pitch)
                if row < n && column < n {
                    hold = Hold(touch: id, row: row, column: column, began: touch.timestamp, point: point)
                }
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let d = drags[id], !d.dead else { continue }
            let point = touch.location(in: self)
            d.trace.append((touch.timestamp, point))
            if d.trace.count > 12 { d.trace.removeFirst() }
            let moved = hypot(point.x - d.start.x, point.y - d.start.y)
            d.radius = max(d.radius, touch.majorRadius)     // the area grows while touching down
            let broad = d.radius > broadRadius
            if hold?.touch == id && (moved > 10 || broad) { cancelHold() }
            // An area after all, although it already started as a finger: take it back and judge again.
            if broad && !d.lines.isEmpty && !d.startedBroad && abs(d.angle) < 90
                && touch.timestamp - d.began < 0.3 {
                abort(d)
                d.anchor = point
                d.anchorRadius = touch.majorRadius
                d.anchorTime = touch.timestamp
            }
            if d.lines.isEmpty {
                if broad {
                    settle(d, touch, point)
                } else if moved > 10 {
                    begin(d, point)
                }
            }
            if !d.lines.isEmpty { d.angle = angle(d, point) }
        }
    }

    /// While touching down, the center of an area drifts in some direction. So first wait
    /// until it stops growing, then require a clear direction.
    private func settle(_ d: Drag, _ touch: UITouch, _ point: CGPoint) {
        if touch.majorRadius > d.anchorRadius + 5 {
            d.anchor = point
            d.anchorRadius = touch.majorRadius
            d.anchorTime = touch.timestamp
            return
        }
        let dx = abs(point.x - d.anchor.x), dy = abs(point.y - d.anchor.y)
        guard touch.timestamp - d.anchorTime > 0.04, max(dx, dy) > 28, max(dx, dy) > 2 * min(dx, dy) else { return }
        d.start = d.anchor
        begin(d, point)
    }

    private func abort(_ d: Drag) {
        for line in d.lines {
            for j in 0..<n {
                let t = tiles[index(line, j, d.horizontal)]
                t.angle = 0
                t.previous = 0
            }
        }
        d.lines = []
        d.history = []
        d.angle = 0
    }

    private func begin(_ d: Drag, _ point: CGPoint) {
        let dx = point.x - d.start.x, dy = point.y - d.start.y
        let horizontal = abs(dx) > abs(dy)
        let sign: CGFloat = (horizontal ? dx : dy) > 0 ? 1 : -1
        let board = boardRect
        let across = horizontal ? d.start.y : d.start.x      // across the swipe direction
        let edge = horizontal ? board.minY : board.minX
        var hit = d.radius > broadRadius ? lines(under: across, radius: d.radius, from: edge) : []
        if hit.isEmpty { hit = lines(at: across, from: edge) }
        if hit.isEmpty { return }
        let low = horizontal ? board.minX : board.minY
        let high = horizontal ? board.maxX : board.maxY
        let start = horizontal ? d.start.x : d.start.y
        let current = horizontal ? point.x : point.y
        let origin = sign > 0 ? max(start, low) : min(start, high)   // only count from the edge of the matrix
        if (current - origin) * sign <= 0 || store.locked { return }
        if store.crossOnly {
            d.dead = true
            Haptics.shared.no()
            return
        }
        for other in drags.values where other !== d && !other.lines.isEmpty {
            if other.horizontal != horizontal || other.lines.contains(where: { hit.contains($0) }) { return }
        }
        d.horizontal = horizontal
        d.lines = hit
        d.startedBroad = d.radius > broadRadius
        d.lead = max(0, min(n - 1, Int(floor((origin - low) / pitch))))
        d.origin = origin
        d.pitch = pitch
        d.history = [(CACurrentMediaTime(), 0)]
        for line in hit {
            for j in 0..<n {
                let t = tiles[index(line, j, horizontal)]
                t.tween = nil
                t.angle = 0
                t.previous = 0
                t.lead = j == d.lead && line == hit[0]
                t.axis = horizontal ? .y : .x
            }
        }
    }

    private func angle(_ d: Drag, _ point: CGPoint) -> Double {
        let current = d.horizontal ? point.x : point.y
        return detent(Double((current - d.origin) / d.pitch) * (d.horizontal ? 1 : -1))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        touches.forEach { lift($0, cancelled: false) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touches.forEach { lift($0, cancelled: true) }
    }

    private func lift(_ touch: UITouch, cancelled: Bool) {
        let id = ObjectIdentifier(touch)
        guard let d = drags.removeValue(forKey: id) else { return }
        if hold?.touch == id { cancelHold() }
        if d.lines.isEmpty { return }
        let now = touch.timestamp
        let point = touch.location(in: self)
        d.angle = cancelled ? 0 : angle(d, point)
        var half = Int((abs(d.angle) / 180 + 0.5).rounded(.down)) * (d.angle < 0 ? -1 : 1)
        var duration = 0.22
        var count = 0
        let reference = d.trace.first(where: { now - $0.time < 0.09 }) ?? d.trace[d.trace.count - 1]
        let delta = d.horizontal ? point.x - reference.point.x : point.y - reference.point.y
        let velocity = Double(delta) / max(0.016, now - reference.time)
        if !cancelled && abs(velocity) > 1300 && now - d.began < 0.26 {      // flick
            let direction = (velocity > 0 ? 1 : -1) * (d.horizontal ? 1 : -1)
            count = spins(abs(velocity))
            if (d.angle > 0 && direction > 0) || (d.angle < 0 && direction < 0) {
                count = max(count, Int(ceil(abs(d.angle) / 180)) | 1)        // never turn back
            }
            half = direction * count
            duration = 0.28 + Double(count) * 0.2
        }
        let time = CACurrentMediaTime()
        d.history.append((time, d.angle))
        for line in d.lines {
            if abs(half) % 2 == 1 { store.flip(line: line, horizontal: d.horizontal) }
            for j in 0..<n {
                let t = tiles[index(line, j, d.horizontal)]
                let turned = Double(half) * 180
                t.angle -= turned
                t.previous -= turned
                let distance = Double(abs(j - d.lead))
                let delay = distance * (count > 1 ? 0.045 : lag)
                t.tween = Tween(from: d.angle - turned, start: time + delay, duration: duration,
                                follow: d, released: time, trail: distance * lag,
                                wait: delay, turned: turned)
            }
        }
        store.save()
        checkSolved()
    }

    // MARK: - Holding

    private func holdStep(_ now: Double) {
        guard var h = hold else { return }
        let dt = now - h.began
        if dt < 0.08 { return }
        if !h.buzzing {
            h.buzzing = true
            hold = h
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shuffleBeams()
            CATransaction.commit()
            Haptics.shared.startHold()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.isHidden = false
        ring.position = convert(h.point, to: nil)
        let progress = min(1, (dt - 0.08) / (holdTime - 0.08))
        let t = dt - 0.08
        var pulse = 0.0
        for (a, b, strength) in [(0.0, 0.18, 0.4), (0.2, 0.27, 0.65), (0.32, 0.4, 1.0)] where t >= a && t < b {
            pulse = strength * sin(Double.pi * (t - a) / (b - a))
        }
        // Grows while charging and pulses in the “-..” rhythm, the rays a bit further.
        let scale = CGFloat((0.65 + 0.35 * progress) * (1 + 0.22 * pulse))
        ring.transform = CATransform3DMakeScale(scale, scale, 1)
        ring.opacity = Float(0.65 + 0.35 * progress)
        let reach = CGFloat(0.85 + 0.35 * pulse)
        rays.transform = CATransform3DRotate(CATransform3DMakeScale(reach, reach, 1), CGFloat(t * 0.8), 0, 0, 1)
        for beam in beams {
            let stretch = CGFloat(1 + 0.3 * sin(t * beam.speed + beam.phase))
            beam.layer.transform = CATransform3DScale(CATransform3DMakeRotation(beam.angle, 0, 0, 1), stretch, 1, 1)
        }
        CATransaction.commit()
        if dt >= holdTime {
            hold = nil                  // let the haptics fade out
            ring.isHidden = true
            drags[h.touch]?.dead = true
            cross(h.row, h.column)
        }
    }

    private func cancelHold() {
        if hold?.buzzing == true { Haptics.shared.stopHold() }
        hold = nil
        ring.isHidden = true
    }

    private func cancelAll() {
        cancelHold()
        drags.removeAll()
        for t in tiles {
            t.angle = 0
            t.previous = 0
            t.tween = nil
        }
    }

    private func cross(_ row: Int, _ column: Int) {
        if store.locked || drags.values.contains(where: { !$0.lines.isEmpty }) { return }
        guard case .done(let bought) = store.requestCross(row: row, column: column) else { return }
        let now = CACurrentMediaTime()
        for (k, t) in tiles.enumerated() {
            let y = k / n, x = k % n
            if y != row && x != column { continue }
            var sign: Double
            if y == row && x == column {
                t.axis = .diagonal
                sign = 1
            } else if x == column {
                t.axis = .x
                sign = y < row ? 1 : -1
            } else {
                t.axis = .y
                sign = x < column ? -1 : 1
            }
            if bought { sign = -sign }      // bought ones fold towards the center
            t.angle = -180 * sign
            t.previous = t.angle
            t.lead = true
            let distance = Double(abs(y - row) + abs(x - column))
            t.tween = Tween(from: t.angle, start: now + distance * 0.075, duration: 0.42)
        }
        checkSolved()
    }

    // MARK: - Solved

    private func checkSolved() {
        guard !store.locked, store.solved, !drags.values.contains(where: { !$0.lines.isEmpty }) else { return }
        cancelHold()
        store.markDone()
        winPending = true
        winAt = nil
    }

    private func winStep(_ now: Double) {
        guard winPending, tiles.allSatisfy({ $0.tween == nil }) else { return }
        if let at = winAt {
            if now >= at {
                winPending = false
                celebrate(now)
            }
        } else {
            winAt = now + 0.25
        }
    }

    private func celebrate(_ now: Double) {
        var pattern = Int.random(in: 0..<WinPatterns.count)
        if pattern == lastWin { pattern = (pattern + 1) % WinPatterns.count }
        lastWin = pattern
        let order = WinPatterns.order(pattern, n)
        let maximum = max(order.max() ?? 1, 1)
        let interval = min(0.09, 0.9 / Double(maximum))
        for (k, t) in tiles.enumerated() {
            t.pulse = now + Double(order[k]) * interval
        }
        Haptics.shared.win(times: Set(order).sorted().map { Double($0) * interval })
    }
}
