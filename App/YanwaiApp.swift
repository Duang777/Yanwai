import SwiftUI

@main
struct YanwaiApp: App {
  @Environment(\.scenePhase) private var phase
  @State private var store = StudyStore()
  @State private var tab = Section.learn
  @AppStorage("appLook") private var look = AppLook.voice
  enum Section { case keyboard, learn, notebook, themes }

  var body: some Scene {
    WindowGroup {
      TabView(selection: $tab) {
        Tab("学一句", systemImage: "text.bubble.fill", value: Section.learn) {
          LearnView(store: store) { tab = .keyboard }
        }
        Tab("表达本", systemImage: "books.vertical.fill", value: Section.notebook) {
          Notebook(store: store)
        }
        Tab("主题", systemImage: "paintpalette", value: Section.themes) { ThemeHub(look: $look) }
        Tab("键盘", systemImage: "keyboard", value: Section.keyboard) { Setup() }
      }.tint(look.tint).foregroundStyle(Color.ink).environment(\.appLook, look)
        .preferredColorScheme(look == .library ? .dark : .light)
        .onChange(of: phase, initial: true) { _, current in
          if current == .active { NotebookInbox.receive(into: store) }
        }
    }
  }
}

struct LearnView: View {
  @Environment(\.appLook) private var look
  let store: StudyStore
  let showSetup: () -> Void
  @State private var draft = ""
  @State private var selectedID: String?
  @State private var choosing: Lesson?
  @State private var drill: VariationPlan?
  @State private var sample = 0
  @State private var showCoach = false
  @State private var editing = false
  @State private var manual = ""
  @State private var generated = [Lesson]()
  @State private var pending = false
  @State private var notice = ""
  @State private var generation = 0
  @FocusState private var focused: Bool
  private var request: LearningRequest {
    LearningRequest(draft, from: store.source, to: store.target)
  }
  private var known: [Lesson] { Lesson.find(draft, from: store.source) }
  private var matches: [Lesson] {
    generated.isEmpty ? store.includingSavedFocuses(known) : generated
  }
  private var active: Lesson? { matches.first { $0.id == selectedID } ?? matches.first }
  @State private var ai = TranslationJob()
  @State private var aiSettings = false
  @State private var aiPreview = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if !focused {
          HStack {
            Wordmark()
            Spacer()
            Button {
              aiSettings = true
            } label: {
              Label("AI 设置", systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                .padding(.horizontal, 14).frame(height: 40).background(Color.sheet, in: Capsule())
            }
          }
        }
        if draft.isEmpty && !focused {
          LookBanner(look: look, title: "想说什么？")
        }
        editor
        if request.text.isEmpty {
          suggestions
        } else {
          if let lesson = active {
            resultCard(lesson)
          } else if pending {
            ProgressView("正在查词…").frame(maxWidth: .infinity)
          } else {
            Text("暂时没有本地词义。点「AI 翻译」获取整句，或自填译文。")
              .font(.callout).foregroundStyle(Color.muted)
          }
          if !notice.isEmpty { Text(notice).font(.footnote).foregroundStyle(Color.muted) }
          HStack {
            Button {
              manual = active?.personal?.kind == .word ? "" : active?.text(store.target) ?? ""
              focused = false
              editing = true
            } label: {
              Label("自填译文", systemImage: "pencil")
            }
            Spacer()
            Button {
              focused = false
              showCoach = true
            } label: {
              Label("AI 私教", systemImage: "graduationcap.fill")
            }
          }.font(.subheadline.weight(.medium)).padding(.horizontal, 5).frame(minHeight: 44)
        }
      }.padding(.horizontal, 21).padding(.top, focused ? 6 : 13).padding(.bottom, 55)
    }
    .background(Mist()).scrollDismissesKeyboard(.interactively)
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("完成") { focused = false }
      }
    }
    .onChange(of: request) { _, _ in
      ai.cancel()
      aiPreview = false
      notice = ""
      choosing = nil
      drill = nil
      generated = []
      pending = false
      generation += 1
      if !known.contains(where: { $0.id == selectedID }) { selectedID = nil }
    }
    .onDisappear {
      ai.cancel()
      aiPreview = false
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
      let saved = active.flatMap {
        $0.text(store.source) == request.text ? store.existing($0) : nil
      }
      Coach(
        request: TutorRequest(
          input: request, depth: store.coachingDepth(for: request, card: saved)), store: store,
        original: saved)
    }
    .sheet(item: $drill) { plan in
      VariationDrill(plan: plan, keyboard: nil) { drill = nil }
        .padding(.top, 14).presentationDetents([.medium, .large])
    }
    .sheet(item: $choosing) { item in
      FocusPicker(item, from: store.source, to: store.target, cancel: { choosing = nil }) {
        updated in
        let items = store.prioritizing(updated, among: matches)
        generated = items
        selectedID = items.first?.id
        choosing = nil
      }
      .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $editing) { editTranslation }
    .sheet(isPresented: $aiSettings) { ModelSettings() }
    .sheet(isPresented: $aiPreview, onDismiss: ai.cancel) {
      TranslationPreview(job: ai) {
        let current = request
        ai.confirm(current, networkAllowed: true) { items in
          guard request == current else { return }
          generation += 1
          generated = items
          selectedID = nil
          pending = false
          notice = ""
          aiPreview = false
        }
      } cancel: {
        aiPreview = false
      } settings: {
        aiPreview = false
        aiSettings = true
      }
      .padding(22).presentationDetents([.height(290), .medium, .large]).presentationDragIndicator(
        .visible
      )
      .interactiveDismissDisabled(ai.busy)
    }
  }

  private var editor: some View {
    VStack(spacing: 12) {
      HStack {
        Menu {
          ForEach([Language.zh, .en]) { lang in
            Button(lang.name) {
              guard store.source != lang else { return }
              if let lesson = active, lesson.personal == nil {
                draft = lesson.text(lang)
                selectedID = lesson.id
              }
              store.source = lang
            }
          }
        } label: {
          menuLabel(store.source)
        }
        Image(systemName: "arrow.right").font(.footnote.weight(.semibold)).foregroundStyle(
          Color.muted)
        Menu {
          ForEach(Language.allCases.filter { $0 != store.source }) { lang in
            Button(lang.name) { store.target = lang }
          }
        } label: {
          menuLabel(store.target)
        }
        Spacer()
        if generated.first?.personal?.kind == .ai && !focused {
          Button {
            ai.prepare(request, networkAllowed: true)
            aiPreview = true
          } label: {
            Image(systemName: "arrow.clockwise").frame(width: 36, height: 40)
          }
          .accessibilityLabel("重新翻译")
        }
        if !draft.isEmpty {
          Button {
            draft = ""
            focused = true
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(
              width: 36, height: 40)
          }.accessibilityLabel("清空")
        }
      }
      TextField(store.source == .zh ? "输入要翻译的句子" : "Type a sentence", text: $draft, axis: .vertical)
        .font(
          .system(
            size: look == .lemon ? 27 : 23, weight: look == .lemon ? .heavy : .medium,
            design: look.font)
        ).lineSpacing(4)
        .lineLimit(1...5).focused($focused).autocorrectionDisabled()
        .frame(minHeight: draft.isEmpty ? 78 : 42, alignment: .topLeading)
        .onChange(of: draft) { _, value in
          if value.count > 300 { draft = String(value.prefix(300)) }
        }
      if generated.first?.personal?.kind != .ai || focused {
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
            Label("换一句", systemImage: "shuffle").foregroundStyle(Color.muted).font(
              .subheadline.weight(.medium)
            ).frame(height: 44)
          }
          Spacer()
          Button {
            if request.text.isEmpty {
              focused = true
              return
            }
            focused = false
            ai.prepare(request, networkAllowed: true)
            aiPreview = true
          } label: {
            HStack(spacing: 10) {
              Text("AI 翻译")
              Image(systemName: "arrow.up.right")
            }.font(.system(size: 16, weight: .semibold)).padding(.horizontal, 20).frame(height: 46)
              .background(look.tint, in: Capsule()).foregroundStyle(look.foreground)
          }
        }
      }
    }.padding(18).background(
      look == .library ? Color(rgb: 0x123E3A) : Color.sheet,
      in: RoundedRectangle(cornerRadius: look == .lemon ? 9 : 20)
    )
    .shadow(color: Color.black.opacity(look == .voice ? 0.045 : 0.015), radius: 14, y: 4)
  }

  private func menuLabel(_ language: Language) -> some View {
    HStack(spacing: 6) {
      Text(language.name).font(.system(size: 16, weight: .semibold))
      Image(systemName: "chevron.down").font(.caption2.weight(.bold))
    }.foregroundStyle(Color.ink).frame(minHeight: 40).padding(.horizontal, 9)
  }

  private var suggestions: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack {
        Text("日常表达").font(.headline)
        Spacer()
        Button {
          showSetup()
        } label: {
          Label("设置键盘", systemImage: "keyboard").font(.subheadline.weight(.medium)).frame(
            height: 40)
        }
      }
      if let featured = Lesson.all.first(where: { $0.id == "near" }) {
        ListeningStrip(lesson: featured, source: store.source, target: store.target) {
          draft = featured.text(store.source)
          focused = false
        }
      }
      ForEach(["bill", "slow"], id: \.self) { id in
        if let item = Lesson.all.first(where: { $0.id == id }) {
          Button {
            draft = item.text(store.source)
            focused = false
          } label: {
            HStack(spacing: 9) {
              if look == .lemon {
                Circle().fill(item.id == "bill" ? Color(rgb: 0xDF281C) : look.signal).frame(
                  width: 10, height: 10)
              }
              Text(item.text(store.source)).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
              Rectangle().fill(Color.muted).frame(width: 1, height: 15)
              Text(item.text(store.target)).font(.subheadline).foregroundStyle(Color.muted)
                .lineLimit(1)
              Spacer(minLength: 0)
              Image(systemName: "arrow.up.left").font(.footnote.weight(.semibold))
            }.padding(.horizontal, 16).frame(minHeight: 56).background(
              Color.sheet, in: RoundedRectangle(cornerRadius: 13))
          }
        }
      }
    }
  }

  private func resultCard(_ lesson: Lesson) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(lesson.personal?.kind == .word ? "从原句学词" : lesson.personal?.kind.rawValue ?? "情景表达")
          .font(.subheadline.bold()).foregroundStyle(look.tint)
        Spacer()
        if lesson.allowsSelection(in: store.target) {
          Button {
            focused = false
            choosing = lesson
          } label: {
            Label("选重点", systemImage: "highlighter").font(.subheadline.weight(.semibold)).frame(
              minHeight: 44)
          }
        }
        Button {
          store.toggle(lesson)
        } label: {
          let saved = store.saved(lesson)
          Image(systemName: saved ? "bookmark.fill" : "bookmark").frame(width: 44, height: 44)
            .accessibilityLabel(saved ? "取消收藏" : (lesson.personal?.kind == .word ? "收藏词对" : "收藏句对"))
        }
      }
      if look == .post {
        StampScene().frame(height: 54)
          .overlay(
            Rectangle().strokeBorder(
              Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round, dash: [1, 8])))
      }
      if lesson.personal?.kind == .word {
        Text(lesson.text(store.source)).font(.headline).foregroundStyle(Color.muted)
      }
      Phrase(lesson: lesson, lang: store.target, marker: look.highlight)
        .font(
          .system(
            size: look == .library ? 30 : 26, weight: look == .lemon ? .black : .semibold,
            design: look.font)
        )
        .fixedSize(horizontal: false, vertical: true)
      if matches.count > 1 {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack {
            ForEach(matches) { item in
              Button {
                selectedID = item.id
                focused = false
              } label: {
                Text(item.intent).font(.subheadline.bold()).lineLimit(1).frame(maxWidth: 210)
                  .padding(.horizontal, 14)
                  .frame(height: 36)
                  .background(item.id == lesson.id ? look.tint : .fog, in: Capsule())
                  .foregroundStyle(item.id == lesson.id ? look.foreground : look.tint)
              }
            }
          }
        }.id(matches.first?.id)
      }
      PronunciationGuide(lesson: lesson, language: store.target, suspended: drill != nil)
      if let plan = VariationPlan(lesson, from: store.source, to: store.target) {
        Button {
          focused = false
          drill = plan
        } label: {
          HStack {
            Label("换词练习", systemImage: "arrow.triangle.2.circlepath")
            Spacer()
            Text("用原句再练 \(plan.prompts.count) 种说法").font(.footnote)
            Image(systemName: "chevron.right").font(.caption)
          }.font(.subheadline.bold()).padding(.horizontal, 13).frame(minHeight: 46)
            .foregroundStyle(look.tint).background(
              Color.fog, in: RoundedRectangle(cornerRadius: 13))
        }
      }
      PracticeButton(store: store, lesson: lesson)
    }.padding(18).background(
      look == .library ? Color(rgb: 0x113F3C) : Color.sheet,
      in: RoundedRectangle(cornerRadius: look == .lemon ? 6 : 20))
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
