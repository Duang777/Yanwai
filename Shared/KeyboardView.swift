import SwiftUI
import Translation

@Observable final class Typing {
  var recent = ""
  var paused = UserDefaults.standard.bool(forKey: "paused") {
    didSet {
      UserDefaults.standard.set(paused, forKey: "paused")
      if paused { recent = "" }
    }
  }
  var pinyin = ""
  var restricted = false
  var insert: (String) -> Void = { _ in }
  var delete: () -> Void = {}
  var advance: (() -> Void)?

  func commit(_ text: String) {
    if !paused && !restricted {
      recent = text.contains("\n") ? "" : String((recent + text).suffix(80))
    }
    insert(text)
  }

  func backspace() {
    if !pinyin.isEmpty {
      pinyin.removeLast()
      return
    }
    if !recent.isEmpty { recent.removeLast() }
    delete()
  }

  func clear() {
    recent = ""
    pinyin = ""
  }
}

struct KeyboardView: View {
  let typing: Typing
  let store: StudyStore
  @State private var shift = false
  @State private var symbols = false
  @State private var selected = 0
  @State private var panel = ""
  @State private var translated = ""
  @State private var masked = true
  @AppStorage("practiceSaved") private var practiceSaved = false
  @State private var revealed = false
  @GestureState private var deleting = false
  private var shouldRecall: Bool {
    guard practiceSaved, !revealed, let lesson else { return false }
    return store.saved(lesson)
  }
  private var source: Language { store.source }
  private var target: Language { store.target }
  private var lessons: [Lesson] { Lesson.find(typing.recent, from: source) }
  private var lesson: Lesson? {
    lessons.indices.contains(selected) ? lessons[selected] : lessons.first
  }
  private var disabled: Bool { typing.paused || typing.restricted }
  private var choices: [Candidate] { Pinyin.bundled.candidates(typing.pinyin) }
  private var token: String { source.id + target.id + typing.recent + "|" + typing.pinyin }
  private var guide: String {
    if typing.restricted { return "隐私输入 · 学习已暂停" }
    if disabled { return "学习已暂停" }
    if !translated.isEmpty { return translated }
    if typing.recent.isEmpty { return "试试输入「" + Lesson.all[0].text(source) + "」" }
    return "暂无匹配 · 可在言外准备翻译语言"
  }

  var body: some View {
    VStack(spacing: 0) {
      if typing.pinyin.isEmpty { strip } else { candidates }
      if panel.isEmpty {
        HStack(spacing: 0) {
          if !disabled && typing.pinyin.isEmpty && lessons.count > 1 {
            ForEach(Array(lessons.enumerated()), id: \.element.id) { i, entry in
              Button {
                selected = i
              } label: {
                Text(entry.intent).fontWeight(i == selected ? .semibold : .regular)
                  .underline(i == selected).frame(maxWidth: .infinity, maxHeight: .infinity)
              }
            }
          } else {
            Button {
              panel = "cards"
              masked = true
            } label: {
              Label("收藏", systemImage: "bookmark").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button {
              typing.paused.toggle()
            } label: {
              Label(disabled ? "恢复" : "暂停", systemImage: disabled ? "play" : "pause")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }.disabled(typing.restricted)
          }
          Button {
            panel = "languages"
          } label: {
            Image(systemName: "slider.horizontal.3").frame(width: 48, height: 36)
          }.accessibilityLabel("键盘设置")
        }.font(.system(size: 14)).frame(height: 36)
        letters
      } else {
        details.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      HStack(spacing: 0) {
        if let advance = typing.advance {
          key("", system: "globe", label: "下一个键盘", action: advance).frame(width: 42)
        }
        key(symbols ? "ABC" : "123") {
          symbols.toggle()
          shift = false
        }.frame(width: 49)
        key(source == .zh ? "英" : "中") {
          if !typing.pinyin.isEmpty {
            typing.commit(typing.pinyin)
            typing.pinyin = ""
          }
          store.source = source.other
          typing.clear()
          shift = false
          symbols = false
          panel = ""
        }.frame(width: 46)
        key(source == .zh ? "空格" : "space", plain: true) {
          if let first = choices.first {
            choose(first)
          } else if !typing.pinyin.isEmpty {
            typing.commit(typing.pinyin)
            typing.pinyin = ""
          } else {
            typing.commit(" ")
          }
          panel = ""
        }
        key("换行") {
          if typing.pinyin.isEmpty {
            typing.commit("\n")
          } else {
            typing.commit(typing.pinyin)
            typing.pinyin = ""
          }
          panel = ""
        }.frame(width: 72)
      }.frame(height: 51)
    }
    .padding(.horizontal, 3).padding(.bottom, 4)
    .background(Color.fog).foregroundStyle(Color.ink).buttonStyle(.plain)
    .dynamicTypeSize(.medium ... .large)
    .onChange(of: token) { _, _ in
      translated = ""
      panel = ""
      revealed = false
    }
    .onChange(of: typing.recent) { _, _ in selected = 0 }
    .onChange(of: selected) { _, _ in revealed = false }
    .task(id: token) { await refresh() }
    .task(id: deleting) {
      guard deleting else { return }
      try? await Task.sleep(for: .milliseconds(450))
      while !Task.isCancelled && deleting {
        typing.backspace()
        try? await Task.sleep(for: .milliseconds(95))
      }
    }
  }

  private var strip: some View {
    HStack(spacing: 0) {
      Button {
        panel = panel == "languages" ? "" : "languages"
      } label: {
        HStack(spacing: 3) {
          Text(String(target.name.prefix(1)))
          Image(systemName: "chevron.down").font(.caption2)
        }.frame(width: 48, height: 52)
      }.accessibilityLabel("选择学习语言")
      Button {
        if shouldRecall {
          revealed = true
        } else if !disabled && (lesson != nil || !translated.isEmpty) {
          panel = panel == "note" ? "" : "note"
        } else {
          panel = "languages"
        }
      } label: {
        Group {
          if let lesson, !disabled {
            Phrase(lesson: lesson, lang: target, hidden: shouldRecall).font(
              .system(size: 19, weight: .medium))
          } else {
            Text(guide).font(.system(size: 14)).foregroundStyle(Color.muted)
          }
        }.lineLimit(2).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
      }
      if let lesson, !disabled {
        Button {
          revealed = true
          store.toggle(lesson)
        } label: {
          Image(systemName: store.saved(lesson) ? "bookmark.fill" : "bookmark").frame(
            width: 44, height: 52)
        }.accessibilityLabel("收藏当前表达")
      }
    }.frame(height: 52).background(Color.sheet)
  }

  private var candidates: some View {
    HStack(spacing: 4) {
      Button {
        typing.commit(typing.pinyin)
        typing.pinyin = ""
      } label: {
        Text(typing.pinyin).lineLimit(1).truncationMode(.head).foregroundStyle(Color.muted).padding(
          .leading, 8)
      }.frame(maxWidth: 100)
      Divider()
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(spacing: 0) {
          ForEach(choices, id: \.self) { candidate in
            Button {
              choose(candidate)
            } label: {
              Text(candidate.text).font(.system(size: 19)).padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 48)
            }
          }
        }
      }.id(typing.pinyin)
    }.frame(height: 52).background(Color.sheet)
  }

  private func choose(_ candidate: Candidate) {
    typing.commit(candidate.text)
    typing.pinyin = String(typing.pinyin.dropFirst(candidate.consumed))
  }

  private var letters: some View {
    let rows =
      symbols
      ? [
        "1234567890", source == .zh ? "，。！？；：、（）" : "-/:;()$@\"",
        source == .zh ? "《》“”'…." : ".,?!'#&",
      ]
      : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    return VStack(spacing: 0) {
      ForEach(0..<3) { i in
        HStack(spacing: 0) {
          if i == 2 {
            key("", system: shift ? "shift.fill" : "shift", label: "大写") {
              if symbols { symbols = false } else { shift.toggle() }
            }.frame(width: 48)
          }
          ForEach(Array(rows[i]), id: \.self) { char in
            let letter = shift ? String(char).uppercased() : String(char)
            key(letter, plain: true) {
              if source == .zh && !symbols && !shift {
                if typing.pinyin.count < 48 { typing.pinyin += letter }
              } else {
                if !typing.pinyin.isEmpty {
                  typing.commit(choices.first?.text ?? typing.pinyin)
                  typing.pinyin = ""
                }
                typing.commit(letter)
              }
              shift = false
            }
          }
          if i == 2 {
            key("", system: "delete.left", label: "删除") { typing.backspace() }
              .frame(width: 48)
              .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                  .updating($deleting) { _, pressed, _ in pressed = true })
          }
        }.padding(.horizontal, i == 1 ? 18 : 0)
      }
    }
  }

  private func key(
    _ text: String, system: String? = nil, label: String? = nil, plain: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Group {
        if let system {
          Image(systemName: system).font(.system(size: 18))
        } else {
          Text(text).font(.system(size: text.count == 1 && plain ? 22 : 16))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(plain ? Color.sheet : Color.rule, in: RoundedRectangle(cornerRadius: 7))
      .shadow(color: .black.opacity(0.22), radius: 0, y: 1)
      .padding(.horizontal, 2.5).padding(.vertical, 4).contentShape(Rectangle())
    }.accessibilityLabel(label ?? text)
  }

  private var details: some View {
    VStack(spacing: 8) {
      ScrollView {
        VStack(alignment: .leading, spacing: 5) {
          if panel == "languages" {
            HStack {
              ForEach(Language.allCases.filter { $0 != source }) { lang in
                Button {
                  store.target = lang
                  panel = ""
                } label: {
                  Text(lang.name).pill(target == lang, height: 42)
                }
              }
            }
            Toggle("再遇到收藏时，先遮住重点", isOn: $practiceSaved)
              .font(.subheadline).tint(Color.ink).padding(.horizontal, 4)
            HStack {
              Button {
                typing.paused.toggle()
                panel = ""
              } label: {
                Text(typing.restricted ? "隐私输入" : disabled ? "恢复学习" : "暂停学习")
                  .frame(maxWidth: .infinity, minHeight: 40)
              }.disabled(typing.restricted)
              Button {
                panel = "cards"
                masked = true
              } label: {
                Text("键盘收藏 · \(store.cards.count)").frame(maxWidth: .infinity, minHeight: 40)
              }
            }.font(.subheadline)
          } else if panel == "cards" {
            if store.cards.isEmpty { Text("还没有收藏。看到喜欢的表达时，点右边的书签。") }
            ForEach(store.cards) { card in
              if let item = card.lesson {
                HStack {
                  VStack(alignment: .leading) {
                    Text(item.text(card.from) + " · " + item.intent).font(.caption).foregroundStyle(
                      Color.muted)
                    Phrase(lesson: item, lang: card.to, hidden: masked)
                  }
                  Spacer()
                  Button {
                    store.remove(card)
                  } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                  }
                }
              }
            }
            if !store.cards.isEmpty { Button(masked ? "揭晓答案" : "遮住重点") { masked.toggle() }.pill() }
          } else if let lesson {
            Text(lesson.note)
          } else {
            Text(translated)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      Button("返回键盘") { panel = "" }.pill(true, height: 40)
    }.padding(.horizontal, 10).padding(.vertical, 4)
  }

  @MainActor private func refresh() async {
    let input = typing.recent.trimmingCharacters(in: .whitespacesAndNewlines)
    guard #available(iOS 26, *), !disabled, lesson == nil, typing.pinyin.isEmpty,
      input.count > 1, !input.contains(where: { $0.isNumber }), !input.contains("@"),
      !input.contains("://")
    else { return }
    let id = token
    do {
      try await Task.sleep(for: .milliseconds(420))
      let session = TranslationSession(
        installedSource: .init(identifier: source.id),
        target: .init(identifier: target.id))
      let result = try await session.translate(input)
      guard !Task.isCancelled, token == id, !disabled else { return }
      translated = result.targetText
    } catch { /* Installed languages are optional. Never block input or request downloads here. */
    }
  }
}
