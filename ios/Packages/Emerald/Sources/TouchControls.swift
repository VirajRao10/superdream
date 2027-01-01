import UIKit
import simd

/// The stick exists only under a thumb. Its open brush ring turns so that the
/// loaded end leads the way, and a full push loads the ring with red.
final class TouchStick: UIView {
  static let reach: CGFloat = 46
  private let wash = CAShapeLayer(), ring = CAShapeLayer(), knob = CAShapeLayer()
  private var angle: CGFloat = .pi / 2

  override init(frame: CGRect) {
    super.init(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
    isUserInteractionEnabled = false
    isHidden = true
    let mid = CGPoint(x: 75, y: 75)
    for shape in [wash, ring, knob] {
      shape.position = mid
      layer.addSublayer(shape)
    }
    wash.path = CGPath(ellipseIn: CGRect(x: -58, y: -58, width: 116, height: 116), transform: nil)
    ring.path = TouchInk.ring(57, weight: 13)
    let dab = TouchInk.grip()
    knob.path = dab
    knob.fillColor = TouchInk.chalk.cgColor
    knob.shadowColor = UIColor.black.cgColor
    knob.shadowOpacity = 0.34
    knob.shadowRadius = 4
    knob.shadowOffset = CGSize(width: 0, height: 3)
    knob.shadowPath = dab
    dye(false)
  }
  required init?(coder: NSCoder) { fatalError() }

  private func dye(_ sprint: Bool) {
    let strong = UIAccessibility.isDarkerSystemColorsEnabled
    wash.fillColor = TouchInk.ink.withAlphaComponent(strong ? 0.6 : 0.24).cgColor
    // Ink like the menu rows, and their red when running.
    ring.fillColor = (sprint ? TouchInk.crimson : TouchInk.ink.withAlphaComponent(0.9)).cgColor
  }
  func show(at point: CGPoint) {
    layer.removeAllAnimations()
    center = point
    isHidden = false
    alpha = 1
    move(.zero, sprint: false)
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let bloom = CABasicAnimation(keyPath: "transform.scale")
    bloom.fromValue = 0.82
    bloom.toValue = 1
    bloom.duration = 0.12
    bloom.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(bloom, forKey: "bloom")
  }
  func hide() {
    guard !isHidden else { return }
    UIView.animate(withDuration: 0.13, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
      self.alpha = 0
    } completion: { done in
      if done && self.alpha == 0 { self.isHidden = true }
    }
  }
  func move(_ offset: CGVector, sprint: Bool) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    knob.position = CGPoint(x: 75 + offset.dx, y: 75 + offset.dy)
    if hypot(offset.dx, offset.dy) > 8 { angle = atan2(offset.dy, offset.dx) }
    ring.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
    dye(sprint)
    CATransaction.commit()
  }
}

/// Takes a tap anywhere for "go on", but leaves every button of the views
/// it lies over to them.
final class TouchOnward: UIControl {
  var over = [UIView]()
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    guard super.point(inside: point, with: event) else { return false }
    return !over.contains { !$0.isHidden && $0.hitTest(convert(point, to: $0), with: event) is UIControl }
  }
}

// A dimmer blocks the controls underneath it, but is itself empty space.
final class MenuBackdrop: UIControl {}

extension MenuSwipe {
  @MainActor init(_ scope: String, _ cursor: Int, _ items: [UIView],
    ids: [Int]? = nil, route: Route = .vertical
  ) {
    var frames = [Int: CGRect]()
    for (i, view) in items.enumerated() where !view.isHidden && !view.bounds.isEmpty {
      guard ids?.indices.contains(i) != false else { continue }
      frames[ids?[i] ?? i] = view.frame
    }
    self.init(scope, cursor, frames: frames, route: route)
  }
}

// A drag may contain several strokes. Start a turn at the farthest point
// of the previous stroke so reversing never has to cross touch-down again.
struct MenuSwipe {
  static func direction(_ translation: CGPoint, grid: Bool = false, threshold: CGFloat = 24) -> Int32? {
    let x = abs(translation.x), y = abs(translation.y)
    guard max(x, y) >= threshold else { return nil }
    let h: Int32 = translation.x > 0 ? 16 : 32
    let v: Int32 = translation.y > 0 ? 128 : 64
    // Combined directions describe a screen destination only. The cartridge
    // always gets a sequence of individual presses.
    if grid && min(x, y) >= max(x, y) * 0.55 { return h | v }
    guard max(x, y) >= 1.2 * min(x, y) else { return nil }
    return x > y ? h : v
  }

  struct Motion {
    let direction: Int32
    let steps: Int
    let turning: Bool
  }

  struct Drag {
    private var peak = CGPoint.zero
    private var heading: Int32 = 0
    private var remaining = 0
    private var remainder: CGFloat = 0

    mutating func move(_ point: CGPoint, grid: Bool) -> Motion? {
      let delta = CGPoint(x: point.x - peak.x, y: point.y - peak.y)
      guard point.x.isFinite, point.y.isFinite else { return nil }
      if let next = direction(delta, grid: grid), next != heading {
        heading = next
        remaining = 5
        peak = point
        remainder = max(abs(delta.x), abs(delta.y)) - 24
        return Motion(direction: next, steps: 1 + extraSteps(), turning: true)
      }
      guard heading != 0, direction(delta, grid: grid, threshold: 0.1) == heading else { return nil }
      let dx = heading & 16 != 0 ? delta.x : -delta.x
      let dy = heading & 128 != 0 ? delta.y : -delta.y
      let along = heading & 48 == 0 ? dy : heading & 192 == 0 ? dx : (dx + dy) / 2
      guard along > 0 else { return nil }
      peak = point
      remainder += along
      let n = extraSteps()
      return n > 0 ? Motion(direction: heading, steps: n, turning: false) : nil
    }

    private mutating func extraSteps() -> Int {
      let n = Int(min(CGFloat(remaining), remainder / 72))
      remaining -= n
      remainder.formTruncatingRemainder(dividingBy: 72)
      return n
    }
  }

  enum Route { case vertical, paged, horizontal, grid, cycle }
  let scope: String
  let cursor: Int
  let frames: [Int: CGRect]
  let route: Route
  let count: Int

  init(_ scope: String, _ cursor: Int, frames: [Int: CGRect], route: Route = .vertical) {
    self.scope = scope
    self.cursor = cursor
    self.frames = frames
    self.route = route
    count = 0
  }

  // Scrollable lists include off-screen entries without allocating a frame
  // per item. Their perpendicular axis keeps the cartridge's page controls.
  init(_ scope: String, _ cursor: Int, count: Int, route: Route = .vertical) {
    self.scope = scope
    self.cursor = cursor
    self.count = count
    frames = [:]
    self.route = route
  }

  var isGrid: Bool {
    guard frames.count >= 3, let first = frames.values.first else { return false }
    var wide = false, tall = false
    for rect in frames.values {
      wide = wide || abs(rect.midX - first.midX) >= min(rect.width, first.width) * 0.45
      tall = tall || abs(rect.midY - first.midY) >= min(rect.height, first.height) * 0.45
      if wide && tall { return true }
    }
    return false
  }

  func destination(_ key: Int32, steps: Int, from origin: Int? = nil, wrap: Bool = true) -> Int? {
    guard steps > 0 else { return nil }
    let initial = origin ?? cursor
    if count > 0 {
      guard key == 64 || key == 128, (0..<count).contains(initial) else { return nil }
      if wrap && key == 64 && initial == 0 { return max(0, count - steps) }
      if wrap && key == 128 && initial == count - 1 { return min(count - 1, steps - 1) }
      return max(0, min(count - 1, initial + (key == 128 ? steps : -steps)))
    }
    guard frames[initial] != nil else { return nil }
    var index = initial
    for step in 0..<steps {
      // Only a fresh stroke can wrap. A long flick from the middle stops
      // at the edge instead of unexpectedly bouncing through a short menu.
      if wrap && step == 0, let first = frames.keys.min(), let last = frames.keys.max() {
        if key == 64 && index == first { index = last; continue }
        if key == 128 && index == last { index = first; continue }
      }
      guard let next = neighbor(of: index, toward: key) else { break }
      index = next
    }
    return index
  }

  private func neighbor(of index: Int, toward key: Int32) -> Int? {
    guard let from = frames[index] else { return nil }
    let horizontal = key & 48 != 0, vertical = key & 192 != 0
    var best: (index: Int, score: CGFloat)?
    for (i, to) in frames where i != index {
      let dx = (to.midX - from.midX) * (key & 16 != 0 ? 1 : -1)
      let dy = (to.midY - from.midY) * (key & 128 != 0 ? 1 : -1)
      let width = max(1, min(from.width, to.width))
      let height = max(1, min(from.height, to.height))
      // Compare both axes independently. A wide button can have a diagonal
      // neighbour only one short row below it. Never fill a missing cell.
      if horizontal && dx < width * 0.45 { continue }
      if vertical && dy < height * 0.45 { continue }
      let score: CGFloat
      if horizontal && vertical { score = dx / width + dy / height }
      else if horizontal { score = dx + abs(dy) * 1.6 }
      else { score = dy + abs(dx) * 1.6 }
      if let old = best, old.score < score || (old.score == score && old.index < i) { continue }
      best = (i, score)
    }
    return best?.index
  }

  // Direction only. Re-read the live cursor after each edge. A visual
  // neighbour may be several D-pad presses away in the cartridge.
  func key(to goal: Int) -> Int32? {
    guard cursor != goal else { return nil }
    switch route {
    case .paged:
      if abs(cursor - goal) >= 7 || goal == 0 || goal == count - 1 { return cursor < goal ? 16 : 32 }
      return cursor < goal ? 128 : 64
    case .vertical: return cursor < goal ? 128 : 64
    case .horizontal: return cursor < goal ? 16 : 32
    case .cycle: return 32
    case .grid:
      // Includes sparse bag commands and three-move grids.
      var queue: [(Int, Int32)] = [(cursor, 0)]
      var seen = Set([cursor])
      for _ in 0..<frames.count {
        guard !queue.isEmpty else { break }
        let (i, first) = queue.removeFirst()
        if i == goal { return first }
        let neighbors: [(Int, Int32)] = [
          (i - 2, 64), (i + 2, 128), (i ^ 1, i.isMultiple(of: 2) ? 16 : 32),
        ]
        for (next, key) in neighbors where frames[next] != nil && seen.insert(next).inserted {
          queue.append((next, first == 0 ? key : first))
        }
      }
      return nil
    }
  }

  struct Travel {
    let start: MenuSwipe
    private(set) var goal: Int
    private var lastSent: Int?
    private var neutral = false
    private var budget = 0
    private var wrapKey: Int32?
    private var checkingWrap = 0

    init(_ start: MenuSwipe) {
      self.start = start
      goal = start.cursor
    }

    private func matches(_ live: MenuSwipe) -> Bool {
      live.scope == start.scope && live.route == start.route && live.count == start.count
        && live.frames.keys == start.frames.keys
    }

    mutating func move(_ motion: Motion, on live: MenuSwipe) -> Bool {
      guard matches(live) else { return false }
      // Retarget a reversal immediately instead of draining a queue of
      // earlier steps. A grid goal may still be between cartridge rows.
      var origin = goal
      if motion.turning && !live.isGrid {
        origin = live.cursor
      }
      guard let next = live.destination(motion.direction, steps: motion.steps,
        from: origin, wrap: motion.turning) else { return false }
      if motion.turning {
        lastSent = nil
        wrapKey = nil
        checkingWrap = 0
        if live.route == .vertical && origin == live.cursor {
          let first = live.count > 0 ? 0 : live.frames.keys.min()
          let last = live.count > 0 ? live.count - 1 : live.frames.keys.max()
          if (motion.direction == 64 && origin == first && next > origin)
            || (motion.direction == 128 && origin == last && next < origin) {
            wrapKey = motion.direction
          }
        }
      }
      goal = next
      budget = max(48, 8 * live.count)
      return true
    }

    mutating func pulse(_ live: MenuSwipe) -> Int32? {
      guard matches(live) else { return nil }
      if neutral { neutral = false; return 0 }
      if live.cursor == goal { lastSent = nil; return 0 }
      guard budget > 0 else { return nil }
      budget -= 1
      if live.cursor == lastSent {
        // Some cartridge lists wrap on their own. If the boundary key
        // was ignored, reach the opposite end using ordinary cursor steps.
        guard checkingWrap > 0 else { return 0 }
        checkingWrap -= 1
        if checkingWrap > 0 { return 0 }
      }
      checkingWrap = 0
      guard let key = wrapKey ?? live.key(to: goal) else { return nil }
      if wrapKey != nil { wrapKey = nil; checkingWrap = 4 }
      lastSent = live.cursor
      neutral = true
      return key
    }
  }
}

struct MenuTapArea {
  static func clear(_ point: CGPoint, in safe: CGRect, controls: [CGRect]) -> Bool {
    guard safe.contains(point), point.y >= safe.minY + 60 else { return false }
    return !controls.contains { $0.insetBy(dx: -20, dy: -20).contains(point) }
  }

  static func allows(_ point: CGPoint, in root: UIView) -> Bool {
    var controls = [CGRect]()
    func collect(_ parent: UIView) {
      for child in parent.subviews.reversed() where !child.isHidden && child.alpha > 0.01 {
        if child is MenuBackdrop { break }
        if child is UIControl && child.isUserInteractionEnabled {
          let rect = child.convert(child.bounds, to: root)
          if rect.intersects(root.bounds) { controls.append(rect) }
        } else if child.isUserInteractionEnabled {
          collect(child)
        }
      }
    }
    collect(root)
    return clear(point, in: root.bounds.inset(by: root.safeAreaInsets), controls: controls)
  }
}

/// Everything a thumb needs while Emerald is a place instead of a screen.
final class TouchControls: UIView {
  let pilot = TouchPilot()
  let pad = UIView()  // The stick's home, for assistive technology and tests
  private let stick = TouchStick()
  private let deed = TouchTag()
  private let menu = TouchMark(.menu, id: "Menu", label: "Menu")
  private let item = TouchMark(.menu, id: "Registered item", label: "Registered item")
  private let shelf = TouchMark(.cartridge, id: "Library", label: "Game library", quiet: true)
  private let original = TouchMark(.word("GBA"), id: "GBA", label: "Original screen", quiet: true)
  var library: (() -> Void)?
  var flip: (() -> Void)?
  /// A tap which belongs to the open dialogue or menu, not to the world.
  var advance: ((Bool) -> Void)?
  /// World to clip for this view's bounds, from the frame on screen.
  var camera: (() -> simd_float4x4)?

  enum Service { case field, panel }
  /// Panels keep the Library and Classic buttons, and own the rest of the screen.
  var serves = Service.field {
    didSet {
      guard oldValue != serves else { return }
      drop()
      let panel = serves == .panel
      pad.isHidden = panel
      if panel {
        shown = nil
        for view in [deed, menu, item] as [UIView] {
          view.isHidden = true
          view.alpha = 0
        }
      }
    }
  }
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let hit = super.hitTest(point, with: event)
    return serves == .panel && hit === self ? nil : hit
  }
  private var layout: TouchLayout?
  private var field: TouchField?
  private var stage = TouchPilot.Stage.waiting
  private var offered: TouchTarget?
  private var shown: TouchTarget?
  private var seen = 0, missed = 0
  private var registered = -1
  private var quiet = 0

  private struct Thumb {
    let id: Int
    var origin: CGPoint
    let start: CGPoint
    let time: TimeInterval
    var canTap: Bool
    var sprint = false
    var last = CGPoint.zero
  }
  private var thumb: Thumb?
  private var taps = [Int: CGPoint]()
  private var advancing: Int?
  private var heading: Int32 = 0
    private var remaining = 0

  private let turn = UISelectionFeedbackGenerator()
  private let press = UIImpactFeedbackGenerator(style: .rigid)
  private let release = UIImpactFeedbackGenerator(style: .soft)
  private let hint = UIImpactFeedbackGenerator(style: .soft)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isMultipleTouchEnabled = true
    isHidden = true
    pad.isUserInteractionEnabled = false
    pad.isAccessibilityElement = true
    pad.accessibilityIdentifier = "Move"
    pad.accessibilityLabel = "Move"
    pad.accessibilityHint = "Drag to walk. Push further to run."
    pad.accessibilityTraits = .allowsDirectInteraction
    addSubview(pad)
    for view in [stick, deed, item, menu, shelf, original] { addSubview(view) }
    deed.accessibilityIdentifier = "Action"
    deed.isHidden = true
    deed.changed = { [weak self] in self?.act($0) }
    for mark in [menu, item, shelf, original] {
      mark.changed = { [weak self] in self?.feel($0) }
    }
    menu.addAction(UIAction { [weak self] _ in self?.pilot.tap(8) }, for: .primaryActionTriggered)
    item.addAction(UIAction { [weak self] _ in self?.pilot.tap(4) }, for: .primaryActionTriggered)
    shelf.addAction(UIAction { [weak self] _ in self?.library?() }, for: .primaryActionTriggered)
    original.addAction(UIAction { [weak self] _ in self?.flip?() }, for: .primaryActionTriggered)
    pad.accessibilityCustomActions = zip([2, 1, 3, 4], ["north", "south", "west", "east"]).map { face, name in
      UIAccessibilityCustomAction(name: "Step \(name)") { [weak self] _ in
        guard let self, let field, stage == .walking else { return false }
        pilot.step(face, at: field)
        return true
      }
    } + [UIAccessibilityCustomAction(name: "Check ahead") { [weak self] _ in self?.check() ?? false }]
  }
  required init?(coder: NSCoder) { fatalError() }

  // MARK: Frame by frame

  func arrange(_ next: TouchLayout) {
    layout = next
    pad.frame = next.thumb
    menu.center = next.menu
    item.center = next.item
    shelf.center = next.library
    original.center = next.original
    place()
  }
  private func place() {
    guard let layout else { return }
    deed.center = CGPoint(x: layout.action.x - deed.bounds.width / 2, y: layout.action.y)
    // Never over the person or thing it is about. Step above it instead.
    guard let shown, shown.object != -1, let m = camera?(),
      let foot = project(Float(shown.x), 0, Float(shown.z), m),
      let head = project(Float(shown.x), 1.5, Float(shown.z), m)
    else { return }
    let half = max(18, (foot.y - head.y) * 0.4)
    let body = CGRect(x: foot.x - half, y: head.y, width: 2 * half, height: foot.y - head.y + 8)
    if deed.frame.insetBy(dx: -8, dy: -8).intersects(body) {
      deed.center.y = max(layout.original.y + 60, body.minY - 12 - deed.bounds.height / 2)
    }
  }

  /// Let go of everything at once, for a change of presentation or a pause.
  func drop() {
    thumb = nil
    taps.removeAll()
    if advancing != nil { advance?(false) }
    advancing = nil
    stick.hide()
    deed.lift()
    heading = 0
    pilot.reset()
  }

  func update(_ field: TouchField?, stage next: TouchPilot.Stage) {
    self.field = field
    let free = next == .walking && field != nil
    if next != stage {
      stage = next
      quiet = 0
      if !next.acceptsStick {
        drop()
      } else if next == .transition {
        // Keep the finger, never a queued interaction with the previous map.
        thumb?.canTap = false
        taps.removeAll()
        pilot.reset()
      } else if var t = thumb {
        steer(&t, to: t.last)
        thumb = t
      }
    }
    quiet += 1
    // A door or a step between maps locks the field for a moment. Do not blink.
    let present = free || ((next == .waiting || next == .transition) && quiet < 14 && !menu.isHidden)
    fade(menu, present)
    if let id = field.map({ Int($0.registered) }), id != registered { register(id) }
    fade(item, present && registered > 0)
    offer(free ? field : nil)
    if free, pad.accessibilityValue == nil { pad.accessibilityValue = "" }
  }

  private func fade(_ view: UIView, _ on: Bool) {
    guard view.isHidden == on || (on && view.alpha == 0) else { return }
    if on {
      view.isHidden = false
      UIView.animate(withDuration: 0.16, delay: 0, options: .allowUserInteraction) { view.alpha = 1 }
    } else {
      view.isHidden = true
      view.alpha = 0
    }
  }

  private func register(_ id: Int) {
    registered = id
    var name = [CChar](repeating: 0, count: 48), detail = [CChar](repeating: 0, count: 256)
    var pixels = [UInt32](repeating: 0, count: 576)
    guard id > 0, marketProductRead(Int32(id), &name, &detail, &pixels) else {
      if id > 0 { registered = 0 }
      return
    }
    let data = pixels.withUnsafeBytes { Data($0) }
    guard let provider = CGDataProvider(data: data as CFData),
      let image = CGImage(
        width: 24, height: 24, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 96,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return }
    item.glyph = .pixels(image)
    item.accessibilityLabel = String(cString: name).capitalized
  }

  static func title(_ kind: TouchKind) -> String {
    switch kind {
    case TouchTalk: return "Talk"
    case TouchRead: return "Read"
    case TouchPickUp: return "Pick up"
    case TouchOpen: return "Open"
    case TouchPC: return "PC"
    case TouchWatch: return "Watch"
    case TouchPlay: return "Play"
    case TouchPlant: return "Plant"
    case TouchWater: return "Water"
    case TouchPickBerry: return "Pick"
    case TouchCut: return "Cut"
    case TouchSmash: return "Rock Smash"
    case TouchStrength: return "Strength"
    case TouchSurf: return "Surf"
    case TouchClimb: return "Waterfall"
    case TouchDive: return "Dive"
    case TouchSurface: return "Surface"
    default: return "Check"
    }
  }

  // The button follows the way the traveller looks on screen, with the other
  // component of a diagonal as second choice.
  private func pick(_ field: TouchField) -> TouchTarget? {
    let around = [field.around.0, field.around.1, field.around.2, field.around.3]
    func ready(_ face: Int) -> TouchTarget? {
      guard (1...4).contains(face) else { return nil }
      let t = around[face - 1]
      return t.kind == TouchNothing || t.kind == TouchEnter ? nil : t
    }
    let face = looking?() ?? Int(field.face)
    if let t = ready(face) { return t }
    let v = pilot.push
    if thumb != nil, abs(v.x) > 0.3, abs(v.y) > 0.3,
      let t = ready(face > 2 ? (v.y > 0 ? 1 : 2) : (v.x > 0 ? 4 : 3))
    { return t }
    if field.here.kind != TouchNothing { return field.here }
    return field.acro ? TouchTarget(kind: TouchNothing, key: 2, face: 0, x: 0, z: 0, object: -1) : nil
  }
  /// The facing in the picture, which leads the cartridge by a few frames.
  var looking: (() -> Int)?

  private func offer(_ field: TouchField?) {
    let next = field.flatMap(pick)
    if let next {
      let same = offered.map { $0.kind == next.kind && $0.x == next.x && $0.z == next.z && $0.object == next.object } ?? false
      seen = same || shown?.kind == next.kind ? seen + 1 : 1
      offered = next
      missed = 0
    } else {
      offered = nil
      seen = 0
      missed += 1
    }
    if let offered, seen > 4 || shown != nil {
      let fresh = shown == nil || shown!.kind != offered.kind || shown!.object == -1 && offered.object != -1
      shown = offered
      guard fresh else { return }
      deed.write(offered.object == -1 ? "Hop" : Self.title(offered.kind))
      place()
      deed.isHidden = false
      deed.alpha = 1
      deed.layer.removeAllAnimations()
      deed.paint()
      hint.impactOccurred(intensity: 0.32)
      press.prepare()
    } else if shown != nil, field == nil || missed > 5 {
      shown = nil
      deed.lift()
      UIView.animate(withDuration: 0.11, delay: 0, options: .beginFromCurrentState) {
        self.deed.alpha = 0
      } completion: { _ in
        if self.shown == nil { self.deed.isHidden = true }
      }
    }
  }

  // MARK: Acting

  private func feel(_ down: Bool) {
    down ? press.impactOccurred(intensity: 0.6) : release.impactOccurred(intensity: 0.35)
  }
  private func act(_ down: Bool) {
    feel(down)
    guard let shown, let field else {
      pilot.hop = false
      return
    }
    if shown.object == -1 { pilot.hop = down }
    else if down { pilot.perform(shown, at: field) }
  }
  @discardableResult private func check() -> Bool {
    guard let field, stage == .walking else { return false }
    let face = looking?() ?? Int(field.face)
    pilot.perform(
      shown.flatMap { $0.object == -1 ? nil : $0 }
        ?? TouchTarget(kind: TouchNothing, key: 1, face: Int32(face), x: field.x, z: field.z, object: 0),
      at: field)
    return true
  }

  /// Screen point of a place in the world.
  private func project(_ x: Float, _ y: Float, _ z: Float, _ m: simd_float4x4) -> CGPoint? {
    let q = m * SIMD4<Float>(x, y, z, 1)
    guard q.w > 0.01 else { return nil }
    return CGPoint(
      x: CGFloat(0.5 + 0.5 * q.x / q.w) * bounds.width, y: CGFloat(0.5 - 0.5 * q.y / q.w) * bounds.height)
  }
  private func distance(_ p: CGPoint, _ x: Int32, _ z: Int32, height: Float, _ m: simd_float4x4) -> CGFloat? {
    guard let a = project(Float(x), 0, Float(z), m), let b = project(Float(x), height, Float(z), m) else { return nil }
    let d = CGVector(dx: b.x - a.x, dy: b.y - a.y)
    let t = max(0, min(1, ((p.x - a.x) * d.dx + (p.y - a.y) * d.dy) / max(1, d.dx * d.dx + d.dy * d.dy)))
    return hypot(p.x - a.x - d.dx * t, p.y - a.y - d.dy * t)
  }
  private func target(at p: CGPoint) -> TouchTarget? {
    guard let field, stage == .walking, let m = camera?(),
      let foot = project(Float(field.x), 0, Float(field.z), m),
      let side = project(Float(field.x) + 1, 0, Float(field.z), m)
    else { return nil }
    let tile = hypot(side.x - foot.x, side.y - foot.y)
    let reach = max(30, tile * 0.62)
    let around = [field.around.0, field.around.1, field.around.2, field.around.3]
    var best: (CGFloat, TouchTarget)?
    for t in around where t.kind != TouchNothing {
      let height: Float = t.kind == TouchEnter ? 1.7 : t.object > 0 ? 1.35 : 0.8
      if let d = distance(p, t.x, t.z, height: height, m), d < reach, d < best?.0 ?? .infinity { best = (d, t) }
    }
    if let best { return best.1 }
    // The traveller, or the bare ground ahead: hidden things are found by
    // looking, exactly as with A.
    let face = looking?() ?? Int(field.face)
    guard (1...4).contains(face) else { return nil }
    let own = distance(p, field.x, field.z, height: 1.3, m) ?? .infinity
    if field.here.kind != TouchNothing, own < reach { return field.here }
    let ahead = directions[face - 1].0
    let next = distance(p, field.x + ahead.x, field.z + ahead.y, height: 0.4, m) ?? .infinity
    guard min(own, next) < reach else { return nil }
    return TouchTarget(kind: TouchNothing, key: 1, face: Int32(face), x: field.x, z: field.z, object: 0)
  }

  // MARK: Touches

  // A finger is a number, a place and a time, so a rehearsal can play one too.
  func began(_ id: Int, at p: CGPoint, time: TimeInterval) {
    guard serves == .field else { return }
    if !stage.acceptsStick {
      if advancing == nil {
        advancing = id
        advance?(true)
      }
    } else if thumb == nil {
      // Buttons receive their own touches. Anywhere else can start a drag.
      thumb = Thumb(id: id, origin: p, start: p, time: time, canTap: stage == .walking, last: p)
      stick.show(at: p)
      press.impactOccurred(intensity: 0.4)
      turn.prepare()
    } else if stage == .walking {
      taps[id] = p
    }
  }
  func moved(_ id: Int, to p: CGPoint) {
    guard var t = thumb, t.id == id else { return }
    t.last = p
    steer(&t, to: p)
    thumb = t
  }
  private func steer(_ t: inout Thumb, to p: CGPoint) {
    var d = CGVector(dx: p.x - t.origin.x, dy: p.y - t.origin.y)
    var r = hypot(d.dx, d.dy)
    if r >= 9 { t.canTap = false }
    // The ring follows a thumb that outruns it, so a reversal answers at once.
    let slack = TouchStick.reach + 12
    if r > slack {
      t.origin.x += d.dx * (1 - slack / r)
      t.origin.y += d.dy * (1 - slack / r)
      d = CGVector(dx: p.x - t.origin.x, dy: p.y - t.origin.y)
      r = slack
      stick.center = t.origin
    }
    t.sprint = r > (t.sprint ? 31 : 37)
    let shown = min(1, TouchStick.reach / max(r, 0.01))
    stick.move(CGVector(dx: d.dx * shown, dy: d.dy * shown), sprint: t.sprint && field?.shoes == true)
    guard stage == .walking else { return }
    pilot.sprint = t.sprint
    let push = Self.shape(d)
    pilot.push = push
    let key = push == .zero ? 0 : TouchPilot.cardinal(push, holding: heading)
    if key != heading {
      heading = key
      if key != 0 {
        turn.selectionChanged()
        turn.prepare()
      }
    }
  }

  /// Points of travel to a stick vector: rest, look, walk, run.
  static func shape(_ d: CGVector) -> V2 {
    let r = hypot(d.dx, d.dy)
    guard r > 8 else { return .zero }
    var angle = atan2(d.dy, d.dx)
    // Straight ahead is easy to hold. Diagonals stay free.
    let quarter = CGFloat.pi / 2, near = (angle / quarter).rounded() * quarter
    let off = angle - near, snap = 0.17, open = 0.42
    if abs(off) < snap { angle = near }
    else if abs(off) < open { angle = near + (off > 0 ? 1 : -1) * open * (abs(off) - snap) / (open - snap) }
    let length: CGFloat = r < 17 ? 0.16 : min(1, 0.13 + 0.87 * (0.5 + 0.5 * (r - 17) / 14))
    return V2(Float(cos(angle) * length), Float(sin(angle) * length))
  }

  func ended(_ id: Int, at p: CGPoint, time: TimeInterval, cancelled: Bool = false) {
    if id == advancing {
      advancing = nil
      advance?(false)
    } else if let t = thumb, t.id == id {
      thumb = nil
      pilot.push = .zero
      pilot.sprint = false
      heading = 0
      stick.hide()
      if !cancelled { release.impactOccurred(intensity: 0.25) }
      if !cancelled, t.canTap, time - t.time < 0.3, hypot(p.x - t.start.x, p.y - t.start.y) < 9 {
        touchWorld(at: p)
      }
    } else if let start = taps.removeValue(forKey: id), !cancelled, hypot(p.x - start.x, p.y - start.y) < 16 {
      touchWorld(at: p)
    }
  }
  private func touchWorld(at p: CGPoint) {
    guard let field, let target = target(at: p) else { return }
    feel(true)
    pilot.perform(target, at: field)
  }
  private func each(_ touches: Set<UITouch>, _ act: (Int, CGPoint, TimeInterval) -> Void) {
    for t in touches { act(ObjectIdentifier(t).hashValue, t.location(in: self), t.timestamp) }
  }
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    each(touches) { began($0, at: $1, time: $2) }
  }
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    each(touches) { id, p, _ in moved(id, to: p) }
  }
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    each(touches) { ended($0, at: $1, time: $2) }
  }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    each(touches) { ended($0, at: $1, time: $2, cancelled: true) }
  }
}
