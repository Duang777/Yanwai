import SwiftUI
import Translation

@main
struct YanwaiApp: App {
  @State private var store = StudyStore()
  @State private var tab = Section.learn
  enum Section { case keyboard, learn, notebook }

  var body: some Scene {
    WindowGroup {
      TabView(selection: $tab) {
        Tab("学一句", systemImage: "text.bubble.fill", value: Section.learn) {
          LearnView(store: store) { tab = .keyboard }
        }
        Tab("表达本", systemImage: "books.vertical.fill", value: Section.notebook) {
          Notebook(store: store)
        }
        Tab("键盘", systemImage: "keyboard", value: Section.keyboard) { Setup(store: store) }
      }.tint(Color.deep).foregroundStyle(Color.ink).fontDesign(.rounded)
    }
  }
}

struct LearnView: View {
  let store: StudyStore
  let showSetup: () -> Void
  @State private var draft = ""
  @State private var selectedID: String?
  @State private var sample = 0
  @State private var showCoach = false
  @State private var editing = false
  @State private var manual = ""
  @State private var generated = [Lesson]()
  @State private var pending = false
  @State private var notice = ""
  @State private var config: TranslationSession.Configuration?
  @State private var generation = 0
  @FocusState private var focused: Bool
  private var request: LearningRequest {
    LearningRequest(draft, from: store.source, to: store.target)
  }
  private var known: [Lesson] { Lesson.find(draft, from: store.source) }
  private var matches: [Lesson] { known.isEmpty ? generated : known }
  private var active: Lesson? { matches.first { $0.id == selectedID } ?? matches.first }
  private var examples: [(String, String)] {
    store.source == .zh
      ? [("books.vertical", "我明天想去图书馆"), ("cup.and.saucer", "咖啡我请"), ("tram", "我在路上了")]
      : [
        ("books.vertical", "I want to go to the library tomorrow."),
        ("cup.and.saucer", "Coffee’s on me."), ("tram", "I’m on my way."),
      ]
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        if !focused && draft.isEmpty {
          Masthead(title: "今天想说什么？", detail: "把刚刚想到的话，变成练习。")
        }
        VStack(alignment: .leading, spacing: 16) {
          if !focused && !draft.isEmpty {
            HStack {
              Text("学一句").font(.system(size: 28, weight: .heavy, design: .rounded))
              Spacer()
              Finch().frame(width: 62, height: 62)
            }
          }
          editor
          if request.text.isEmpty {
            suggestions
          } else {
            if let lesson = active {
              resultCard(lesson)
            } else if pending {
              ProgressView("查找表达中…").frame(maxWidth: .infinity)
            } else {
              Text("这句话暂时没有离线结果，可以准备系统语言包，或填入你知道的译文。")
                .font(.callout).foregroundStyle(Color.muted)
            }
            if !notice.isEmpty { Text(notice).font(.footnote).foregroundStyle(Color.muted) }
            if known.isEmpty {
              HStack(spacing: 12) {
                Button {
                  translate()
                } label: {
                  Label("整句翻译", systemImage: "translate").pill(active == nil)
                }.disabled(pending)
                Button {
                  manual = active?.personal?.kind == .word ? "" : active?.text(store.target) ?? ""
                  focused = false
                  editing = true
                } label: {
                  Label("自填译文", systemImage: "pencil").pill()
                }
              }
            }
            Button {
              focused = false
              showCoach = true
            } label: {
              Label("用 AI 练不同场合的说法", systemImage: "quote.bubble")
                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
            }
          }
        }.padding(.horizontal, 18).padding(.bottom, 30).padding(.top, focused ? 14 : 0)
          .offset(y: focused || !draft.isEmpty ? 0 : -22)
      }
    }
    .background(
      LinearGradient(
        colors: [Color.sky, Color.paper, Color.paper], startPoint: .top, endPoint: .bottom
      ).ignoresSafeArea()
    ).scrollDismissesKeyboard(.interactively)
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("完成") { focused = false }
      }
    }
    .onChange(of: request) { _, _ in
      config = nil
      notice = ""
      generated = []
      pending = false
      generation += 1
      if !known.contains(where: { $0.id == selectedID }) { selectedID = nil }
    }
    .task(id: request) {
      let current = request
      guard !current.text.isEmpty, known.isEmpty, generated.isEmpty else { return }
      let ticket = generation
      pending = true
      do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
      let items = await LiveStudy.resolve(current)
      guard !Task.isCancelled, ticket == generation, current == request else { return }
      generated = store.personalized(items, for: current)
      pending = false
    }
    .sheet(isPresented: $showCoach) {
      Coach(input: draft, target: store.target, lesson: active?.personal == nil ? active : nil)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $editing) { editTranslation }
    .translationTask(
      config,
      action: TranslationWork.action(text: draft) { [current = request] message, success in
        guard current == request else { return }
        if success {
          setPair(message, kind: .system)
        } else {
          pending = false
          notice = message
        }
      })
  }

  private var editor: some View {
    VStack(spacing: 13) {
      HStack(spacing: 12) {
        Menu {
          ForEach([Language.zh, .en]) { lang in
            Button(lang.name) {
              guard lang != store.source else { return }
              if let lesson = active, lesson.personal == nil {
                selectedID = lesson.id
                draft = lesson.text(lang)
              }
              store.source = lang
            }
          }
        } label: {
          menuLabel(store.source)
        }
        Image(systemName: "arrow.right").font(.footnote.weight(.bold)).foregroundStyle(Color.muted)
        Menu {
          ForEach(Language.allCases.filter { $0 != store.source }) { lang in
            Button(lang.name) { store.target = lang }
          }
        } label: {
          menuLabel(store.target)
        }
        Spacer()
        Button {
          showSetup()
        } label: {
          Image(systemName: "keyboard").font(.system(size: 20)).frame(width: 44, height: 44)
        }.accessibilityLabel("设置键盘")
      }
      HStack(alignment: .top) {
        TextField(
          store.source == .zh ? "输入你想说的话…" : "Type something…", text: $draft, axis: .vertical
        )
        .font(.system(size: 23, weight: .semibold, design: .rounded))
        .lineLimit(1...5).focused($focused).autocorrectionDisabled()
        .onChange(of: draft) { _, value in
          if value.count > 300 { draft = String(value.prefix(300)) }
        }
        if !draft.isEmpty {
          Button {
            draft = ""
            focused = true
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(
              width: 36, height: 36)
          }.accessibilityLabel("清空")
        }
      }
      if draft.isEmpty || focused {
        HStack {
          Button {
            focused = false
            for _ in Lesson.all.indices {
              sample = (sample + 1) % Lesson.all.count
              let next = Lesson.all[sample].text(store.source)
              if next != draft {
                draft = next
                break
              }
            }
          } label: {
            Label("换个例句", systemImage: "shuffle").font(.subheadline.weight(.semibold))
          }
          Spacer()
          Button {
            if draft.isEmpty { focused = true } else { focused = false }
          } label: {
            HStack(spacing: 7) {
              Text(draft.isEmpty ? "开始输入" : "学这句")
              Image(systemName: "arrow.right")
            }.font(.system(size: 16, weight: .bold)).padding(.horizontal, 19).frame(height: 44)
              .background(Color.brand, in: Capsule()).foregroundStyle(.white)
          }
        }
      }
    }.paperCard()
  }

  private func menuLabel(_ language: Language) -> some View {
    HStack(spacing: 6) {
      Text(language.name).font(.system(size: 16, weight: .bold))
      Image(systemName: "chevron.down").font(.caption2.weight(.bold))
    }.frame(height: 36).padding(.horizontal, 13).background(Color.fog, in: Capsule())
  }

  private var suggestions: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text("试试这些话").font(.title3.bold())
      ForEach(examples, id: \.1) { icon, text in
        Button {
          draft = text
          focused = false
        } label: {
          HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).frame(width: 26)
            Text(text).multilineTextAlignment(.leading).font(.body.weight(.semibold))
              .foregroundStyle(Color.ink)
            Spacer()
            Image(systemName: "arrow.up.left").font(.footnote.bold())
          }.padding(.horizontal, 18).frame(minHeight: 60).background(
            Color.sheet, in: RoundedRectangle(cornerRadius: 20))
        }
      }
      Button {
        showSetup()
      } label: {
        Label("在其他 App 里使用言外", systemImage: "keyboard").font(.subheadline.bold())
          .frame(maxWidth: .infinity, minHeight: 46)
      }
    }
  }

  private func resultCard(_ lesson: Lesson) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(lesson.personal?.kind == .word ? "从原句学词" : lesson.personal?.kind.rawValue ?? "情景表达")
          .font(.subheadline.bold()).foregroundStyle(Color.deep)
        Spacer()
        Button {
          store.toggle(lesson)
        } label: {
          let saved = store.saved(lesson)
          Label(
            saved ? "已收藏" : (lesson.personal?.kind == .word ? "收藏词对" : "收藏句对"),
            systemImage: saved ? "bookmark.fill" : "bookmark"
          ).font(.subheadline.bold()).frame(minHeight: 40)
        }
      }
      if matches.count > 1 {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack {
            ForEach(matches) { item in
              Button {
                selectedID = item.id
                focused = false
              } label: {
                Text(item.intent).font(.subheadline.bold()).lineLimit(1).padding(.horizontal, 14)
                  .frame(height: 36)
                  .background(item.id == lesson.id ? Color.brand : .fog, in: Capsule())
                  .foregroundStyle(item.id == lesson.id ? Color.white : .deep)
              }
            }
          }
        }
      }
      if lesson.personal?.kind == .word {
        Text(lesson.text(store.source)).font(.headline).foregroundStyle(Color.muted)
      }
      Phrase(lesson: lesson, lang: store.target).font(
        .system(size: 29, weight: .bold, design: .rounded)
      )
      .fixedSize(horizontal: false, vertical: true)
      PronunciationGuide(lesson: lesson, language: store.target)
      PracticeButton(store: store, lesson: lesson)
    }.paperCard()
  }

  private var editTranslation: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 20) {
        Text(draft).font(.headline).lineLimit(4)
        TextField("输入\(store.target.name)译文", text: $manual, axis: .vertical)
          .lineLimit(3...6).paperCard()
        Button {
          editing = false
          setPair(manual, kind: .edited)
        } label: {
          Text("生成练习").pill(true)
        }
        .disabled(
          manual.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || manual.count > 1200)
        Spacer()
      }.padding(20).background(Color.paper).navigationTitle("自填译文").navigationBarTitleDisplayMode(
        .inline
      )
      .toolbar { Button("取消") { editing = false } }
    }
  }

  private func translate() {
    focused = false
    pending = true
    notice = ""
    if config == nil {
      config = .init(
        source: .init(identifier: store.source.id), target: .init(identifier: store.target.id))
    } else {
      config?.invalidate()
    }
  }

  private func setPair(_ translation: String, kind: PersonalLesson.Kind) {
    generation += 1
    let ticket = generation
    let current = request
    pending = true
    Task {
      let cards = await LearningEngine.shared.make(current, translation: translation, kind: kind)
      guard ticket == generation, current == request else { return }
      pending = false
      if cards.isEmpty {
        notice = "没有生成新译文，请检查语种或重新输入。"
        return
      }
      selectedID = nil
      generated = cards
      notice = ""
    }
  }
}
