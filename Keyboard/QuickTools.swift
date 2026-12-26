import SwiftUI

struct QuickTools: View {
  let typing: InputSession
  let colors: KeyColors
  let source: Language
  let settings: () -> Void
  let close: () -> Void

  private enum Section: String, CaseIterable {
    case replies = "回复"
    case dictionary = "词库"
    case pinned = "常用语"
    case emoji = "表情"
    case punctuation = "符号"
  }
  @State private var tab = Section.replies
  @State private var language: Language
  @State private var editing = false
  @State private var feedback: String?

  init(
    typing: InputSession, colors: KeyColors, source: Language, settings: @escaping () -> Void,
    close: @escaping () -> Void
  ) {
    self.typing = typing
    self.colors = colors
    self.source = source
    self.settings = settings
    self.close = close
    _language = State(initialValue: source)
  }

  var body: some View {
    VStack(spacing: 7) {
      HStack(spacing: 2) {
        ForEach(Section.allCases, id: \.self) { item in
          Button {
            tab = item
            editing = false
          } label: {
            Text(item.rawValue).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
              .frame(maxWidth: .infinity, minHeight: 36)
              .background(tab == item ? colors.accent : .clear, in: Capsule())
              .foregroundStyle(tab == item ? colors.inverse : colors.ink)
          }
        }
        Button(action: settings) {
          Image(systemName: "slider.horizontal.3").frame(width: 39, height: 38)
        }.accessibilityLabel("学习设置")
      }
      if tab == .replies {
        HStack {
          ForEach(Language.allCases) { lang in
            Button {
              language = lang
            } label: {
              Text(lang.name).font(.subheadline.weight(language == lang ? .bold : .regular))
                .frame(maxWidth: .infinity, minHeight: 33)
                .background(language == lang ? colors.marker : .clear, in: Capsule())
            }
          }
        }
      }
      ScrollView {
        switch tab {
        case .replies:
          LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6
          ) {
            ForEach(
              [
                "ok", "thanks", "way", "near", "wait", "slow", "sorry", "time", "tomorrow", "night",
                "morning", "bye",
              ], id: \.self
            ) { id in
              if let lesson = Lesson.all.first(where: { $0.id == id }) {
                let text = lesson.text(language)
                Button {
                  enter(text)
                } label: {
                  VStack(spacing: 1) {
                    Text(text).font(.subheadline.weight(.medium))
                    if source != language { Text(lesson.text(source)).font(.caption).opacity(0.75) }
                  }.frame(maxWidth: .infinity, minHeight: 43).background(
                    colors.cap, in: RoundedRectangle(cornerRadius: 10))
                }
              }
            }
          }
        case .pinned: pinned
        case .dictionary: dictionary
        case .emoji, .punctuation:
          let emoji = tab == .emoji
          let symbols =
            emoji
            ? "😀😄😁😂🤣🥹😊😍😘🤗🤔😅😎😭😱😴🙃🥳🤩😇👍👏🤝🙏👌✌️🙌💪🫶❤️💕🔥🎉✨🌹🌙☀️☕️🎂🍻✅🎁🚀🐱🐶👀💬📍"
            : "，。？！、；：“”‘’【】《》（）「」『』…—～@#%&*+-=/_:;~$€¥£₩°℃→←↑↓√×÷^|\\<>{}[]·•©®™"
          LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 8), spacing: 5
          ) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, c in
              Button {
                typing.insertShortcut(String(c))
              } label: {
                Text(String(c)).font(.system(size: emoji ? 24 : 19))
                  .frame(maxWidth: .infinity, minHeight: 41)
                  .background(colors.cap, in: RoundedRectangle(cornerRadius: 9))
              }
            }
          }.id(tab)
        }
      }
      HStack(spacing: 6) {
        tool("chevron.left", "光标左移") { typing.moveCursor(by: -1) }
        tool("chevron.right", "光标右移") { typing.moveCursor(by: 1) }
        tool("delete.left", "删除") { typing.backspace() }
        Button(action: close) {
          Label("返回键盘", systemImage: "keyboard").font(.subheadline.bold()).frame(
            maxWidth: .infinity, minHeight: 42
          )
          .background(colors.accent, in: Capsule()).foregroundStyle(colors.inverse)
        }
      }
    }.padding(.horizontal, 9).padding(.vertical, 6)
  }

  private var dictionary: some View {
    VStack(alignment: .leading, spacing: 8) {
      if typing.disabled {
        Text("学习暂停时不显示个人词库。")
      } else {
        if !typing.truncated, let recent = typing.translationInput(at: typing.revision) {
          let term = PersonalTerm.suggested(recent)
          if term.valid && !typing.personalDictionary.entries.contains(where: { $0.text == recent })
          {
            Button {
              guard typing.matchesHost(recent) else {
                feedback = "输入位置已变，请重试。"
                return
              }
              do {
                let updated = try DictionaryVault.edit { try $0.save(term) }
                typing.reloadTerms(updated)
                feedback = "已加入本机词库。"
              } catch { feedback = error.localizedDescription }
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Label("加入词库 · " + term.text, systemImage: "plus.circle.fill").font(
                  .subheadline.bold())
                Text(
                  [term.spelling, term.shortcut].filter { !$0.isEmpty }.joined(separator: " · ")
                ).font(.caption.monospaced())
              }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
          }
        }
        if let feedback { Text(feedback).font(.footnote) }
        Text("在言外 App 的「键盘 → 个人词库」中添加、改读音或删除。").font(.caption).opacity(0.82)
        ForEach(typing.personalDictionary.entries) { word in
          Button {
            enter(word.text)
          } label: {
            HStack {
              Text(word.text).font(.headline)
              Spacer()
              Text(word.shortcut.isEmpty ? word.spelling : word.shortcut).font(
                .caption.monospaced())
            }.padding(.horizontal, 12).frame(minHeight: 42).background(
              colors.cap, in: RoundedRectangle(cornerRadius: 11))
          }
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private var pinned: some View {
    VStack(spacing: 6) {
      HStack {
        Text("仅存本机键盘 · \(typing.shortcuts.count)/30").font(.caption)
        Spacer()
        Button(editing ? "完成" : "管理") { editing.toggle() }.frame(minWidth: 44, minHeight: 34)
      }
      if !typing.disabled, !typing.truncated,
        let text = typing.translationInput(at: typing.revision),
        !typing.shortcuts.contains(text), typing.shortcuts.count < 30
      {
        let revision = typing.revision
        Button {
          typing.pin(text, at: revision)
        } label: {
          Label("存为常用语 · " + text, systemImage: "plus.circle.fill").font(.subheadline.bold())
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
      } else if typing.shortcuts.isEmpty {
        Text("用言外输入一句话，再来这里保存。").font(.subheadline)
      }
      ForEach(typing.shortcuts, id: \.self) { text in
        HStack {
          Button {
            enter(text)
          } label: {
            Text(text).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
              .padding(.horizontal, 12).background(
                colors.cap, in: RoundedRectangle(cornerRadius: 10))
          }.disabled(editing)
          if editing { tool("trash", "移除常用语") { typing.unpin(text) } }
        }
      }
    }
  }

  private func enter(_ text: String) {
    typing.insertShortcut(text)
    close()
  }

  private func tool(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).frame(width: 52, height: 42).background(
        colors.function, in: RoundedRectangle(cornerRadius: 10))
    }.accessibilityLabel(label)
  }
}
