import AVFoundation
import SwiftUI

@MainActor @Observable
final class Pronouncer: NSObject, AVSpeechSynthesizerDelegate {
  enum Mode: String, CaseIterable {
    case sentence = "整句"
    case slow = "慢速"
    case focus = "重点"

    var icon: String {
      switch self {
      case .sentence: "speaker.wave.2.fill"
      case .slow: "tortoise.fill"
      case .focus: "scope"
      }
    }
  }

  var completionMessage = "跟着说一遍，再试试遮住重点。"
  private(set) var mode: Mode?
  private(set) var feedback: String?
  private(set) var speaking = false
  private var current: ObjectIdentifier?
  private var timeout: Task<Void, Never>?
  private var synthesizer: AVSpeechSynthesizer?

  func stop() {
    timeout?.cancel()
    timeout = nil
    mode = nil
    feedback = nil
    speaking = false
    current = nil
    synthesizer?.stopSpeaking(at: .immediate)
  }

  func play(_ mode: Mode, text: String, language: Language) {
    let toggledOff = self.mode == mode
    stop()
    guard !toggledOff, !text.isEmpty else { return }
    let locale = language.speechLocale
    let preferred = AVSpeechSynthesisVoice(language: locale)
    let installed = AVSpeechSynthesisVoice.speechVoices().filter {
      $0.language == locale && $0.voiceTraits.isEmpty
    }.max { $0.quality.rawValue < $1.quality.rawValue }
    let voice =
      (installed?.quality.rawValue ?? 0) > (preferred?.quality.rawValue ?? 0)
      ? installed : preferred
    guard let voice else {
      feedback = "没有可用的\(language.name)语音，请在系统辅助功能中下载。"
      return
    }

    if synthesizer == nil {
      let speaker = AVSpeechSynthesizer()
      speaker.usesApplicationAudioSession = false
      speaker.delegate = self
      synthesizer = speaker
    }
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    utterance.rate = mode == .slow ? 0.35 : mode == .focus ? 0.42 : 0.48
    self.mode = mode
    let id = ObjectIdentifier(utterance)
    current = id
    feedback = "正在准备语音…"
    synthesizer?.speak(utterance)
    timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled, let self, self.current == id, !self.speaking else { return }
      self.stop()
      self.feedback = "未能启动语音，请检查系统语音资源或在言外 App 中重试。"
    }
  }

  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance
  ) {
    let id = ObjectIdentifier(utterance)
    Task { @MainActor [weak self] in
      guard let self, self.current == id else { return }
      self.speaking = true
      self.feedback = "正在朗读 · \(self.mode?.rawValue ?? "")"
    }
  }

  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    finished(ObjectIdentifier(utterance), cancelled: false)
  }

  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
  ) {
    finished(ObjectIdentifier(utterance), cancelled: true)
  }

  private nonisolated func finished(_ id: ObjectIdentifier, cancelled: Bool) {
    Task { @MainActor [weak self] in
      guard let self, self.current == id else { return }
      self.timeout?.cancel()
      self.current = nil
      self.mode = nil
      self.speaking = false
      self.feedback = cancelled ? "朗读已中断" : self.completionMessage
    }
  }
}

struct ListeningControls: View {
  let player: Pronouncer
  let text: String
  let language: Language
  var focus: String?
  var surface: Color = .fog
  var ink: Color = .ink

  var body: some View {
    HStack(spacing: 7) {
      ForEach(Pronouncer.Mode.allCases, id: \.self) { mode in
        if mode != .focus || focus != nil {
          let active = player.mode == mode
          Button {
            player.play(mode, text: mode == .focus ? focus ?? text : text, language: language)
          } label: {
            Label(
              active ? "停止" : mode == .sentence && focus == nil ? "朗读" : mode.rawValue,
              systemImage: active ? "stop.fill" : mode.icon
            )
            .font(.system(size: 14, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.82)
            .frame(maxWidth: .infinity, minHeight: 42)
            .foregroundStyle(active ? surface : ink)
            .background(active ? ink : surface, in: Capsule())
          }
          .accessibilityLabel(active ? "停止朗读" : "朗读" + mode.rawValue)
        }
      }
    }.buttonStyle(.plain)
  }
}

struct PronunciationGuide: View {
  @Environment(\.appLook) private var look
  let lesson: Lesson
  let language: Language
  var suspended = false
  @State private var player = Pronouncer()

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let reading = lesson.reading(language) {
        Text(
          (lesson.personal == nil ? language.readingLabel : lesson.readingTitle) + "   " + reading
        )
        .font(.system(size: 16)).foregroundStyle(Color.muted)
        .fixedSize(horizontal: false, vertical: true)
      }
      ListeningControls(
        player: player, text: lesson.text(language), language: language,
        focus: lesson.personal?.kind == .word ? nil : lesson.segments(language).1,
        surface: look.highlight, ink: Color.ink)
      if let feedback = player.feedback {
        Text(feedback).font(.footnote).foregroundStyle(Color.muted)
      }
      Text(lesson.teachingNote(language)).font(.body).foregroundStyle(Color.muted).lineSpacing(4)
    }
    .onChange(of: suspended) { _, active in if active { player.stop() } }
    .onChange(of: lesson.id) { player.stop() }
    .onChange(of: language) { player.stop() }
    .onDisappear { player.stop() }
  }
}
