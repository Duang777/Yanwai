import FoundationModels
import SwiftUI

private enum TutorMode: String, CaseIterable {
  case casual = "日常说"
  case polite = "更礼貌"
  case practice = "开口练"
}

/// One visible request per lesson. Switching tone or revealing the answer never contacts a model.
struct TutorPanel: View {
  let request: TutorRequest
  var keyboard: KeyColors? = nil
  var networkAllowed = true
  var savedFocus: String? = nil
  @State private var depthOverride: CoachingDepth?
  @State private var useSavedFocus = false
  @State private var scene = TutorScene.general
  private var lessonRequest: TutorRequest {
    var current = request
    if useSavedFocus, let savedFocus { current.practiceFocus = savedFocus }
    current.depth = depthOverride ?? request.depth
    current.scene = scene
    return current
  }
  var practice: (() -> Void)? = nil
  var translate: (() -> Void)? = nil
  var insert: ((String) -> Void)? = nil
  let close: () -> Void
  let study: (Lesson) -> Void
  @Environment(\.appLook) private var look
  @State private var service: ModelService?
  @State private var ready = false
  @State private var unavailable: String?
  @State private var error: String?
  @State private var result: TutorLesson?
  @State private var mode = TutorMode.casual
  @State private var revealed = false
  @State private var voice = Pronouncer()
  @State private var work: Task<Void, Never>?
  private var accent: Color { keyboard?.accent ?? look.tint }
  private var inverse: Color { keyboard?.inverse ?? look.foreground }
  private var ink: Color { keyboard?.ink ?? .ink }
  private var compact: Bool { keyboard != nil }
  private var input: LearningRequest { request.input }
  private var local: TutorReply? { TutorReply.offline(lessonRequest) }

  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 6 : 15) {
      HStack {
        Label(result?.local == true ? "离线小课" : "AI 私教", systemImage: "graduationcap.fill")
          .font(compact ? .headline : .title2.bold())
        Text(input.source.name + " → " + input.target.name).font(.caption).opacity(0.76)
        Spacer()
        Button(action: close) {
          Image(systemName: "xmark").font(.headline).frame(width: 40, height: 38)
        }.accessibilityLabel("关闭私教")
      }
      if let result {
        Picker("学习方式", selection: $mode) {
          ForEach(TutorMode.allCases, id: \.self) { Text($0.rawValue) }
        }.pickerStyle(.segmented)
        content(result)
      } else {
        preview
      }
    }
    .padding(.horizontal, compact ? 12 : 21).padding(.vertical, compact ? 6 : 22)
    .foregroundStyle(ink).buttonStyle(.plain)
    .onAppear(perform: prepare)
    .onChange(of: mode) { _, _ in
      voice.stop()
      revealed = false
    }
    .onDisappear {
      work?.cancel()
      voice.stop()
    }
  }

  private var preview: some View {
    VStack(alignment: .leading, spacing: 9) {
      if ready {
        Picker("说话场合", selection: $scene) {
          ForEach(TutorScene.allCases, id: \.self) { Text($0.rawValue) }
        }.pickerStyle(.segmented).disabled(work != nil)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          Text(input.text).font(compact ? .title3.bold() : .title2.bold())
          if ready {
            Picker(
              "讲解难度",
              selection: Binding(
                get: { depthOverride ?? request.depth }, set: { depthOverride = $0 })
            ) {
              ForEach(CoachingDepth.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented).disabled(work != nil)
          }
          if let focus = request.practiceFocus {
            Text("练习重点 · " + focus).font(.headline)
          }
          if let savedFocus, ready {
            Toggle("练收藏里的「" + savedFocus + "」", isOn: $useSavedFocus)
              .font(.subheadline).disabled(work != nil).tint(accent)
          }
          if let error {
            Text(error).font(.footnote.weight(.medium))
          } else if !compact {
            Text("对比日常和礼貌说法，学一个用法，再开口练。").font(.subheadline)
          }
          if let unavailable {
            Text(unavailable).font(.footnote).opacity(0.8)
            if local == nil, let lesson = Lesson.find(input.text, from: input.source).first {
              Text("离线用法 · " + lesson.teachingNote(input.target)).font(.subheadline)
            }
          } else if ready {
            Text(
              service.map { "仅将原句、已选重点、场合、难度和教学要求发给 \($0.destination)（\($0.model)）。不附带复习记录。" }
                ?? "使用设备端模型，原句留在本机。"
            )
            .font(.footnote).opacity(0.8)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      HStack(spacing: 8) {
        if let practice { action("练原句", primary: !ready && local == nil, run: practice) }
        if let translate, practice == nil || local == nil && ready {
          action("只翻译", primary: false, run: translate)
        }
        if local != nil { action("离线小课", primary: !ready) { start(offline: true) } }
        if ready {
          action(work != nil ? "生成中…" : service == nil ? "本机讲解" : "同意并讲解") { start(offline: false) }
        }
      }.disabled(work != nil)
    }
  }

  private func content(_ result: TutorLesson) -> some View {
    let practice = mode == .practice
    let item =
      practice ? result.practice ?? result.casual : mode == .casual ? result.casual : result.polite
    let hidden = practice && !revealed
    return VStack(spacing: 6) {
      ScrollView {
        VStack(alignment: .leading, spacing: compact ? 6 : 13) {
          Text(
            (practice ? (result.practice == nil ? "回想原句 · " : "换个情景 · ") : "")
              + item.text(input.source)
          )
          .font(.subheadline).opacity(0.8)
          Phrase(
            lesson: item, lang: input.target, hidden: hidden,
            marker: keyboard?.marker ?? look.highlight
          )
          .font(compact ? .title3.bold() : .title.bold())
          if hidden {
            Text("先试着补全整句，再揭晓答案。").font(.subheadline)
          } else {
            if let reading = item.reading(input.target) {
              Text(item.readingTitle + "  " + reading).font(.subheadline).opacity(0.8)
            }
            if !practice { Text(result.tip).font(.subheadline) }
            if let feedback = voice.feedback { Text(feedback).font(.caption) }
          }
          if !result.local { Text("AI 生成，请核对语义。").font(.caption).opacity(0.7) }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.id(mode)
      HStack(spacing: 8) {
        if hidden {
          action("揭晓答案") { revealed = true }
        } else {
          Button {
            voice.play(.sentence, text: item.text(input.target), language: input.target)
          } label: {
            Image(systemName: voice.mode == nil ? "speaker.wave.2.fill" : "stop.fill").frame(
              width: 44, height: 44
            ).background(keyboard?.cap ?? .fog, in: Circle())
          }.accessibilityLabel("朗读")
          if let insert, !practice {
            action("追加到原文", primary: false) { insert(item.text(input.target)) }
          }
          let transfer = compact && practice && result.practice != nil
          action(compact ? (transfer ? "学原句" : "学这句") : "加入表达本") {
            study(transfer ? result.casual : item)
          }
        }
      }
    }
  }

  private func action(_ title: String, primary: Bool = true, run: @escaping () -> Void) -> some View
  {
    Button(action: run) {
      Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 44)
        .foregroundStyle(primary ? inverse : ink)
        .background(primary ? accent : keyboard?.cap ?? .fog, in: Capsule())
    }
  }

  private func prepare() {
    do {
      let configured = try ModelVault.read()
      if configured?.model.lowercased().contains("hy-mt") == true { throw AIError.teacher }
      if configured != nil && !networkAllowed { throw AIError.access }
      if configured == nil {
        guard #available(iOS 26, *), LiveStudy.supportsDevice(input),
          SystemLanguageModel.default.supportsLocale(Locale(identifier: "zh-Hans"))
        else { throw AIError.unavailable }
      }
      service = configured
      ready = true
    } catch { unavailable = error.localizedDescription }
  }

  private func start(offline: Bool) {
    guard work == nil else { return }
    error = nil
    work = Task { @MainActor in
      defer { work = nil }
      do {
        let reply: TutorReply
        if offline, let local {
          reply = local
        } else {
          guard !offline, ready else { throw AIError.unavailable }
          let raw: String
          if let service {
            guard networkAllowed else { throw AIError.access }
            raw = try await ChatTranslator.send(
              ChatTranslator.teacherRequest(lessonRequest, service: service))
          } else if #available(iOS 26, *) {
            let session = LanguageModelSession(instructions: lessonRequest.instructions)
            raw = try await session.respond(to: lessonRequest.content).content
          } else {
            throw AIError.unavailable
          }
          reply = try TutorReply.decode(raw, for: lessonRequest)
        }
        let answer = try await LearningEngine.shared.teach(
          lessonRequest, reply: reply, local: offline)
        try Task.checkCancellation()
        result = answer
      } catch {
        guard !Task.isCancelled else { return }
        self.error =
          (error as? AIError) == .invalid
          ? "讲解未通过检查，保留原句。可重试或换用通用对话模型。"
          : (error as? AIError)?.localizedDescription ?? "无法生成，请稍后重试。"
      }
    }
  }
}
