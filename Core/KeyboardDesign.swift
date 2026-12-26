import Foundation

struct KeyboardDesign: Codable, Equatable, Sendable {
  enum Face: String, Codable, CaseIterable {
    case rounded = "圆体"
    case standard = "标准"
    case mono = "等宽"
    case serif = "衬线"
  }

  var background = 0xE4EAF7
  var cap = 0xFFFFFF
  var accent = 0x285AE9
  var radius = 8
  var size = 22
  var face = Face.rounded
  var shadow = true

  static func darkText(on rgb: Int) -> Bool {
    func linear(_ n: Int) -> Double {
      let x = Double(n & 255) / 255
      return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    let light = linear(rgb >> 16) * 0.2126 + linear(rgb >> 8) * 0.7152 + linear(rgb) * 0.0722
    return light > 0.179
  }

  static func blend(_ color: Int, with tint: Int, percent: Int) -> Int {
    var result = 0
    for shift in [0, 8, 16] {
      let value = (color >> shift) & 255
      let end = (tint >> shift) & 255
      result |= ((value * (100 - percent) + end * percent) / 100) << shift
    }
    return result
  }
}

struct DesignShelf: Codable, Equatable {
  private(set) var slots = [Int: KeyboardDesign]()
  var active: Int?

  init() {}
  init(data: Data) {
    guard let decoded = try? JSONDecoder().decode(Self.self, from: data) else { return }
    for (number, design) in decoded.slots where (1...3).contains(number) {
      guard (0...20).contains(design.radius), (16...28).contains(design.size),
        [design.background, design.cap, design.accent].allSatisfy({ (0...0xFFFFFF).contains($0) })
      else { continue }
      slots[number] = design
    }
    if let number = decoded.active, slots[number] != nil { active = number }
  }
  var selection: KeyboardDesign? { active.flatMap { slots[$0] } }
  mutating func save(_ design: KeyboardDesign, in slot: Int) {
    guard (1...3).contains(slot) else { return }
    slots[slot] = design
    active = slot
  }
  mutating func remove(_ slot: Int) {
    slots.removeValue(forKey: slot)
    if active == slot { active = nil }
  }
}
