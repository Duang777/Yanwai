import SwiftUI

@MainActor @Observable
final class KeyboardWardrobe {
  private struct Archive: Codable {
    let skin: String
    let shelf: Data
    let saved: Date
  }

  private(set) var skin = KeyboardSkin.cobalt
  private(set) var shelf = DesignShelf()
  private(set) var warning: String?
  var design: KeyboardDesign { shelf.selection ?? skin.design }
  var colors: KeyColors { shelf.selection?.colors ?? skin.colors }
  var custom: Bool { shelf.selection != nil }
  var name: String { shelf.active.map { "我的设计 \($0)" } ?? skin.title }

  init() { reload() }
  func reload() {
    let local = UserDefaults.standard
    let archives = [local.data(forKey: "designArchive"), try? SharedVault.appearance.data()]
      .compactMap { $0 }.compactMap { try? JSONDecoder().decode(Archive.self, from: $0) }
    guard let latest = archives.max(by: { $0.saved < $1.saved }) else {
      skin = KeyboardSkin(rawValue: local.string(forKey: "keyboardSkin") ?? "") ?? .cobalt
      return
    }
    skin = KeyboardSkin(rawValue: latest.skin) ?? .cobalt
    shelf = DesignShelf(data: latest.shelf)
  }

  func choose(_ preset: KeyboardSkin) {
    skin = preset
    shelf.active = nil
    persist()
  }
  func apply(_ design: KeyboardDesign, slot: Int) {
    shelf.save(design, in: slot)
    persist()
  }
  func remove(_ slot: Int) {
    shelf.remove(slot)
    persist()
  }
  private func persist() {
    do {
      let value = Archive(skin: skin.rawValue, shelf: try JSONEncoder().encode(shelf), saved: .now)
      let data = try JSONEncoder().encode(value)
      UserDefaults.standard.set(data, forKey: "designArchive")
      try SharedVault.appearance.store(data)
      warning = nil
    } catch { warning = "已在此处保存，尚未同步。可直接在键盘上设置。" }
  }
}

struct KeyboardStudio: View {
  let wardrobe: KeyboardWardrobe
  var close: (() -> Void)? = nil
  @State private var editing = false
  @State private var draft = KeyboardDesign()
  @State private var slot = 1
  @State private var control = 0
  @State private var rgb = false

  private var compact: Bool { close != nil }
  private var value: Binding<Int> {
    switch control {
    case 0: $draft.background
    case 1: $draft.cap
    default: $draft.accent
    }
  }

  var body: some View {
    VStack(spacing: compact ? 6 : 14) {
      HStack {
        if editing {
          Button("取消") { editing = false }
          Spacer()
          Text("我的设计 \(slot)").font(.headline)
          Spacer()
          Button("应用") {
            wardrobe.apply(draft, slot: slot)
            editing = false
          }.bold()
        } else {
          Text(wardrobe.name).font(.headline)
          Spacer()
          Button {
            slot = wardrobe.shelf.active ?? (1...3).first { wardrobe.shelf.slots[$0] == nil } ?? 1
            draft = wardrobe.design
            control = 0
            editing = true
          } label: {
            Label("自己设计", systemImage: "slider.horizontal.3").font(.subheadline.bold())
          }
          if let close { Button("完成", action: close).padding(.leading, 10) }
        }
      }.frame(minHeight: 40).padding(.horizontal, 4)
      if editing || !compact {
        KeyPreview(design: editing ? draft : wardrobe.design, compact: compact)
      }
      ScrollView {
        if editing {
          editor
        } else {
          VStack(alignment: .leading, spacing: 12) {
            if let warning = wardrobe.warning { Text(warning).font(.footnote) }
            ForEach(1...3, id: \.self) { number in
              if let existing = wardrobe.shelf.slots[number] {
                HStack {
                  Button {
                    wardrobe.apply(existing, slot: number)
                  } label: {
                    HStack {
                      KeyPreview(design: existing, compact: true).frame(width: 120)
                      Text("设计 \(number)").font(.subheadline)
                      if wardrobe.shelf.active == number {
                        Image(systemName: "checkmark.circle.fill")
                      }
                    }
                  }
                  Spacer()
                  Button {
                    draft = existing
                    slot = number
                    editing = true
                  } label: {
                    Image(systemName: "pencil").frame(width: 40, height: 44)
                  }.accessibilityLabel("编辑设计 \(number)")
                  Button {
                    wardrobe.remove(number)
                  } label: {
                    Image(systemName: "trash").frame(width: 40, height: 44)
                  }.accessibilityLabel("删除设计 \(number)")
                }
              }
            }
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: compact ? 3 : 2),
              spacing: 14
            ) {
              ForEach(KeyboardSkin.allCases) { preset in
                let active = !wardrobe.custom && wardrobe.skin == preset
                Button {
                  wardrobe.choose(preset)
                } label: {
                  VStack(spacing: 6) {
                    KeyPreview(design: preset.design, compact: true)
                    HStack(spacing: 5) {
                      Text(preset.title)
                      if active { Image(systemName: "checkmark.circle.fill") }
                    }.font(.subheadline.weight(active ? .bold : .regular))
                  }.contentShape(Rectangle())
                }.accessibilityLabel(preset.title).accessibilityAddTraits(active ? .isSelected : [])
              }
            }
          }
        }
      }
    }.buttonStyle(.plain)
      .padding(compact ? 10 : 0)
      .onAppear { wardrobe.reload() }
  }

  private var editor: some View {
    VStack(spacing: 14) {
      Picker("编辑内容", selection: $control) {
        ForEach(Array(["底色", "键帽", "强调色", "字形"].enumerated()), id: \.offset) { i, title in
          Text(title).tag(i)
        }
      }.pickerStyle(.segmented)
      if control < 3 {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
          ForEach(
            [
              0xFFFFFF, 0xE6ECFB, 0xB9EDE3, 0xFAD5E5, 0xFFE28A, 0xF6C79C, 0xCFC3FF, 0x242535,
              0x000000, 0x265CF0, 0x008865, 0xC22D68, 0xF47539, 0x6446C4,
            ], id: \.self
          ) { n in
            Button {
              value.wrappedValue = n
            } label: {
              Circle().fill(Color(rgb: n)).frame(width: 32, height: 32)
                .overlay(Circle().stroke(.secondary.opacity(0.24)))
                .overlay {
                  if value.wrappedValue == n {
                    Image(systemName: "checkmark").foregroundStyle(
                      KeyboardDesign.darkText(on: n) ? .black : .white)
                  }
                }.frame(minHeight: 40)
            }.accessibilityLabel(String(format: "#%06X", n))
          }
        }
        Button {
          rgb.toggle()
        } label: {
          Label(String(format: "自定义颜色   #%06X", value.wrappedValue), systemImage: "paintpalette")
        }.font(.subheadline)
        if rgb {
          ForEach([16, 8, 0], id: \.self) { shift in
            HStack {
              Text(shift == 16 ? "R" : shift == 8 ? "G" : "B")
              Slider(
                value: Binding(
                  get: { Double((value.wrappedValue >> shift) & 255) },
                  set: { next in
                    value.wrappedValue =
                      (value.wrappedValue & ~(255 << shift)) | (Int(next) << shift)
                  }), in: 0...255, step: 1)
            }
          }
        }
      } else {
        Picker("字形", selection: $draft.face) {
          ForEach(KeyboardDesign.Face.allCases, id: \.self) { face in Text(face.rawValue).tag(face)
          }
        }.pickerStyle(.segmented)
        Stepper("字号  \(draft.size)", value: $draft.size, in: 16...28)
        Stepper("圆角  \(draft.radius)", value: $draft.radius, in: 0...20, step: 2)
        Toggle("键帽阴影", isOn: $draft.shadow)
      }
      Picker("保存位置", selection: $slot) {
        ForEach(1...3, id: \.self) { slot in Text("设计 \(slot)").tag(slot) }
      }.pickerStyle(.segmented)
      if wardrobe.shelf.slots[slot] != nil { Text("应用将替换设计 \(slot)").font(.footnote) }
    }.padding(.horizontal, 3).padding(.bottom, 12)
  }
}

struct KeyPreview: View {
  let design: KeyboardDesign
  let compact: Bool

  var body: some View {
    let colors = design.colors
    VStack(spacing: compact ? 4 : 7) {
      ForEach(compact ? ["abc"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"], id: \.self) { row in
        HStack(spacing: 4) {
          ForEach(Array(row), id: \.self) { letter in
            Text(String(letter)).font(
              .system(size: compact ? 14 : CGFloat(design.size) * 0.82, design: design.fontDesign)
            )
            .foregroundStyle(KeyboardDesign.darkText(on: design.cap) ? .black : .white)
            .frame(maxWidth: .infinity, minHeight: compact ? 23 : 33)
            .background(
              colors.cap,
              in: RoundedRectangle(cornerRadius: CGFloat(design.radius) * (compact ? 0.5 : 0.9))
            )
            .shadow(color: .black.opacity(design.shadow ? 0.22 : 0), radius: 0, y: 1)
          }
        }.padding(.horizontal, compact ? 0 : CGFloat(10 - row.count) * 14)
      }
      HStack(spacing: 4) {
        RoundedRectangle(cornerRadius: CGFloat(design.radius) / 2).fill(colors.function).frame(
          width: compact ? 15 : 56)
        RoundedRectangle(cornerRadius: CGFloat(design.radius) / 2).fill(colors.cap)
        RoundedRectangle(cornerRadius: CGFloat(design.radius) / 2).fill(colors.accent).frame(
          width: compact ? 22 : 68
        )
        .overlay { if !compact { Image(systemName: "return").foregroundStyle(colors.inverse) } }
      }.frame(height: compact ? 13 : 29)
    }.padding(compact ? 8 : 10).background(
      colors.base, in: RoundedRectangle(cornerRadius: compact ? 10 : 17)
    )
    .accessibilityHidden(true)
  }
}
