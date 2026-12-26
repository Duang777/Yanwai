import AVFoundation
import SwiftUI
import Translation

@main
struct YanwaiApp: App {
  @State private var store = StudyStore()
  @State private var tab = Section.keyboard
  enum Section { case keyboard, learn, notebook }

  var body: some Scene {
    WindowGroup {
      TabView(selection: $tab) {
        Tab("键盘", systemImage: "keyboard", value: Section.keyboard) { Setup(store: store) }
        Tab("学一句", systemImage: "text.bubble", value: Section.learn) {
          LearnView(store: store) { tab = .keyboard }
        }
        Tab("表达本", systemImage: "bookmark", value: Section.notebook) { Notebook(store: store) }
      }.tint(Color.ink).foregroundStyle(Color.ink)
    }
  }
}

struct LearnView: View {
  let store: StudyStore
  @State private var draft = ""
  @State private var selectedID: String?
  @State private var sample = 0
  let showSetup: () -> Void
  @State private var showCoach = false
  @State private var speech = AVSpeechSynthesizer()
  @State private var config: TranslationSession.Configuration?
  @State private var result = ""
  @State private var working = false
  @FocusState private var focused: Bool

  private var matches: [Lesson] { Lesson.find(draft, from: store.source) }
  private var active: Lesson? {
    matches.first { $0.id == selectedID } ?? matches.first
  }
  private var requestID: String { store.source.id + store.target.id + draft }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack {
          Mark()
          Text("言外").font(.system(size: 22, weight: .semibold))
          Spacer()
          Button {
            showSetup()
          } label: {
            Label("设置键盘", systemImage: "keyboard").font(.subheadline.weight(.medium))
              .padding(.horizontal, 14).frame(height: 44).background(Color.sheet, in: Capsule())
          }
        }
        Text("这句话，怎么说？").font(.system(size: 32, weight: .semibold)).minimumScaleFactor(0.75)
          .lineLimit(1)
        HStack(spacing: 12) {
          Menu {
            ForEach([Language.zh, .en]) { lang in
              Button(lang.name) {
                store.source = lang
              }
            }
          } label: {
            language(store.source)
          }
          Image(systemName: "arrow.right").foregroundStyle(Color.muted)
          Menu {
            ForEach(Language.allCases.filter { $0 != store.source }) { lang in
              Button(lang.name) { store.target = lang }
            }
          } label: {
            language(store.target)
          }
          Spacer()
          Button {
            nextExample()
          } label: {
            Label("换一句", systemImage: "arrow.trianglehead.2.clockwise").font(.subheadline)
          }
        }
        HStack {
          TextField("输入你想说的话", text: $draft, axis: .vertical)
            .lineLimit(1...4).font(.title3).focused($focused).autocorrectionDisabled()
            .onChange(of: draft) { _, value in
              if value.count > 300 { draft = String(value.prefix(300)) }
            }
          if !draft.isEmpty {
            Button {
              draft = ""
              focused = true
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(
                width: 40, height: 44)
            }.accessibilityLabel("清空")
          }
        }.padding(.leading, 18).padding(.trailing, 6).padding(.vertical, 9)
          .background(Color.fog, in: RoundedRectangle(cornerRadius: 22))
        if let lesson = active {
          if matches.count > 1 {
            HStack(spacing: 4) {
              ForEach(matches) { item in
                Button {
                  selectedID = item.id
                  focused = false
                } label: {
                  Text(item.intent).font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(item.id == active?.id ? Color.sheet : .clear, in: Capsule())
                }
              }
            }.padding(4).background(Color.fog, in: Capsule())
          }
          lessonCard(lesson)
        } else {
          translation
        }
        if !draft.isEmpty {
          Button {
            showCoach = true
            focused = false
          } label: {
            HStack {
              Image(systemName: "quote.bubble")
              Text("请 AI 讲讲语气和用法")
              Spacer()
              Image(systemName: "chevron.right").font(.caption)
            }.frame(minHeight: 44).padding(.horizontal, 6)
          }
        }
      }.padding(20)
    }
    .scrollDismissesKeyboard(.interactively)
    .background(Color.paper)
    .onAppear { if draft.isEmpty { draft = Lesson.all[sample].text(store.source) } }
    .onChange(of: requestID) { _, _ in
      config = nil
      working = false
      result = ""
      speech.stopSpeaking(at: .immediate)
    }
    .onChange(of: store.source) { previous, next in
      let old = Lesson.find(draft, from: previous)
      if let entry = old.first(where: { $0.id == selectedID }) ?? old.first {
        selectedID = entry.id
        draft = entry.text(next)
      }
    }
    .onChange(of: draft) { _, _ in
      if !matches.contains(where: { $0.id == selectedID }) { selectedID = nil }
    }
    .onChange(of: selectedID) { _, _ in speech.stopSpeaking(at: .immediate) }
    .sheet(isPresented: $showCoach) {
      Coach(input: draft, target: store.target, lesson: active)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    .translationTask(
      config,
      action: TranslationWork.action(text: draft) { [id = requestID] message in
        guard !Task.isCancelled, id == requestID else { return }
        result = message
        working = false
      })
  }

  private func language(_ lang: Language) -> some View {
    HStack(spacing: 5) {
      Text(lang.name).font(.body.weight(.medium))
      Image(systemName: "chevron.down").font(.caption)
    }.frame(minHeight: 44)
  }

  private func nextExample() {
    focused = false
    repeat {
      sample = (sample + 1) % Lesson.all.count
    } while Lesson.all[sample].text(store.source) == draft
    draft = Lesson.all[sample].text(store.source)
  }

  private func lessonCard(_ lesson: Lesson) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Circle().fill(Color.clay).frame(width: 8, height: 8)
        Text(lesson.intent + " · " + store.target.name).font(.subheadline).foregroundStyle(
          Color.muted)
        Spacer()
        Button {
          speech.stopSpeaking(at: .immediate)
          let voice = AVSpeechUtterance(string: lesson.text(store.target))
          voice.voice = AVSpeechSynthesisVoice(
            language: store.target == .zh ? "zh-CN" : store.target.id)
          voice.rate = 0.43
          speech.speak(voice)
        } label: {
          Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
        }
        .accessibilityLabel("朗读")
      }
      Phrase(lesson: lesson, lang: store.target).font(.system(size: 32, weight: .medium))
        .fixedSize(horizontal: false, vertical: true)
      Text(lesson.note).font(.body).foregroundStyle(Color.muted).lineSpacing(5)
      HStack(spacing: 12) {
        Button {
          store.toggle(lesson)
        } label: {
          let saved = store.saved(lesson)
          Label(saved ? "已收藏" : "收藏", systemImage: saved ? "bookmark.fill" : "bookmark").pill()
        }
        PracticeButton(store: store, lesson: lesson)
      }.padding(.top, 6)
    }.paperCard()
  }

  private var translation: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("系统翻译").font(.headline)
      Text(result.isEmpty ? "翻译自定义句子时，系统可能需要先下载语言包。" : result)
        .foregroundStyle(result.isEmpty ? Color.muted : .ink)
      Button {
        focused = false
        working = true
        if config == nil {
          config = .init(
            source: .init(identifier: store.source.id), target: .init(identifier: store.target.id))
        } else {
          config?.invalidate()
        }
      } label: {
        Text(working ? "翻译中…" : "翻译这句话").pill(true)
      }
      .disabled(working || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }.paperCard()
  }
}
