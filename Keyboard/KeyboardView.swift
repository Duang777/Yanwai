import SwiftUI

private enum Panel {
  case keys, languages, cards, note, style, ai, focus, tutor, tools, expanded, typingOptions,
    sentence, chain, repair, reselect, drill
}
private struct Request: Equatable {
  let revision: Int
  let source, target: Language
}

struct KeyboardView: View {
  let typing: InputSession
  let store: StudyStore
  let field: KeyboardField
  @Environment(\.colorScheme) private var scheme
  let wardrobe: KeyboardWardrobe
  @State private var ai = TranslationJob()
  @State private var unavailable = false
  @State private var speaker = Pronouncer()
  @State private var quiz: RecallQuiz?
  @State private var drill: VariationPlan?
  private var colors: KeyColors { wardrobe.colors }
  @State private var reviewError: String?
  @State private var shift = false
  @State private var capsLock = false
  @State private var lastShift = Date.distantPast
  @State private var cursorSteps = 0
  @State private var scrubbing = false
  @State private var dismissedPredictions: Int?
  @State private var repairs = [RepairSuggestion]()
  @State private var completions: [String] = []
  @State private var tutorInput: LearningRequest?
  @State private var savedFocus: String?
  @State private var coachingDepth = CoachingDepth.standard
  @State private var directReview = false
  @State private var glideTask: Task<Void, Never>?
  @State private var glidePreview: GlidePreview?
  private var glideChoices: [GlideChoice] { glidePreview?.choices ?? [] }
  private var gliding: Bool { glideTask != nil || glidePreview?.revision == typing.revision }
  private var glideHint: String {
    if let first = glideChoices.first { return "滑行 · " + first.spelling }
    return glideTask != nil ? "正在识别…" : "没认出这个词"
  }
  private var allowsGlide: Bool {
    !nine && !symbols && panel == .keys && typing.canGlide && (source == .zh || source == .en)
  }
  @State private var symbols = false
  @State private var inlineEnglish = false
  private var chinese: Bool { source == .zh && !inlineEnglish }
  private var nine: Bool { chinese && typing.nineKeys && !symbols }
  @State private var selected = 0
  @State private var panel = Panel.keys
  @State private var generated: [Lesson] = []
  @State private var resolved: Request?
  @State private var reviewing: Card?
  @State private var confirmSave = false
  @State private var copyToApp = false
  @State private var copyFailed = false
  @State private var copiedID: String?
  @State private var masked = true
  @AppStorage("practiceSaved") private var practiceSaved = false
  @AppStorage("practiceRelated") private var practiceRelated = false
  @State private var linkedReminder: StudyStore.Reminder?
  @State private var nextReview: Date?
  @State private var revealed = false
  @GestureState private var deleting = false
  private var shouldRecall: Bool {
    if let quiz { return !quiz.solved }
    return reminder != nil
  }
  private var reminder: StudyStore.Reminder? {
    guard practiceSaved, !revealed, !disabled, typing.pinyin.isEmpty, let lesson else { return nil }
    return store.reminder(for: lesson, includingRelated: practiceRelated)
  }
  private var source: Language { store.source }
  private var target: Language { store.target }
  private var lessons: [Lesson] {
    if resolved == token && !generated.isEmpty { return generated }
    let known = typing.suggestions(from: source)
    return typing.pinyin.isEmpty ? store.includingSavedFocuses(known) : known
  }
  private var learningLanguage: Language { reviewing?.to ?? target }
  private var lesson: Lesson? {
    if let reviewing { return reviewing.lesson }
    return lessons.indices.contains(selected) ? lessons[selected] : lessons.first
  }
  private var disabled: Bool { typing.disabled }
  private var token: Request { Request(revision: typing.revision, source: source, target: target) }
  private var guide: String {
    if typing.restricted { return "隐私输入 · 学习已暂停" }
    if disabled { return "学习已暂停" }
    if inlineEnglish { return "临时英文 · 点「中」返回拼音" }
    if !typing.pinyin.isEmpty { return typing.compositionLabel }

    if unavailable { return "点私教学这句，或点翻译" }
    if typing.translationInput(at: typing.revision) == nil {
      return "言外  |  " + (nine ? "九宫格" : source == .zh ? "拼音" : "English")
    }
    return "正在查找表达…"
  }

  var body: some View {
    VStack(spacing: 0) {
      if panel == .drill, let drill, !disabled {
        VariationDrill(plan: drill, keyboard: colors) { panel = .note }
          .id(drill.id)
      } else if panel == .reselect, let receipt = typing.review {
        ReselectPanel(
          receipt: receipt, colors: colors, showEnglish: source == .zh && target == .en,
          cancel: { panel = .keys }
        ) { choice in
          let result = typing.revise(choice, at: receipt.revision)
          if result == .stale { reviewError = "输入位置已变，未替换" }
          if result == .interrupted { reviewError = "输入框更新中断，请检查原文" }
          panel = .keys
        }
      } else if panel == .repair {
        RepairPanel(options: repairs, colors: colors, cancel: { panel = .keys }) { option in
          typing.applyRepair(option)
          panel = .keys
        }
      } else if panel == .chain, let draft = typing.predictionDraft() {
        PredictionPanel(draft: draft, typing: typing, colors: colors) { panel = .keys }
      } else if panel == .sentence, let path = typing.sentence {
        SentenceEditor(path: path, typing: typing, colors: colors) { panel = .keys }
      } else if panel == .typingOptions {
        TypingOptions(typing: typing, colors: colors) { panel = .keys }
      } else if panel == .tools {
        QuickTools(
          typing: typing, colors: colors, source: source, settings: { panel = .languages },
          close: { panel = .keys })
      } else if panel == .expanded {
        expanded
      } else if panel == .tutor, let input = tutorInput {
        let id = token
        TutorPanel(
          request: TutorRequest(input: input, depth: coachingDepth), keyboard: colors,
          networkAllowed: field.networkAllowed, savedFocus: savedFocus,
          practice: practiceCurrent(input), translate: { previewTranslation(input) },
          insert: typing.truncated
            ? nil
            : { text in
              guard id == token else { return }
              typing.appendTranslation(text, for: input.text, at: id.revision)
              panel = .keys
            }, close: { panel = .keys }
        ) { item in
          guard token == id, !disabled else { return }
          generated = [item]
          resolved = id
          selected = 0
          revealed = true
          panel = .note
        }
      } else if panel == .focus, let item = lesson {
        FocusPicker(item, from: source, to: target, keyboard: colors, cancel: { panel = .note }) {
          updated in
          generated = store.prioritizing(updated, among: lessons)
          resolved = token
          selected = 0
          revealed = true
          panel = .note
        }
      } else if panel == .style {
        KeyboardStudio(wardrobe: wardrobe, close: { panel = .keys })
      } else if panel == .ai {
        TranslationPreview(job: ai) {
          guard let input = typing.translationInput(at: typing.revision) else {
            panel = .keys
            return
          }
          let id = token
          let request = LearningRequest(input, from: source, to: target)
          ai.confirm(request, networkAllowed: field.networkAllowed) { items in
            guard token == id, !disabled, panel == .ai else { return }
            generated = items
            resolved = id
            unavailable = false
            selected = 0
            revealed = true
            panel = .note
          }
        } cancel: {
          panel = .keys
        }
        .padding(16)
      } else {
        strip
        if panel == .keys {
          if gliding {
            GlideBar(
              choices: glideChoices, waiting: glideTask != nil, colors: colors, cancel: cancelGlide,
              choose: acceptGlide)
          } else {
            toolbar
          }
          if nine {
            NineKeyPad(
              typing: typing, wardrobe: wardrobe, symbols: { symbols = true },
              latin: {
                inlineEnglish = true
                shift = false
                capsLock = false
              }
            ) { deleteKey }
          } else {
            GlideSurface(enabled: allowsGlide, accent: colors.accent, finish: matchGlide) {
              letters
            }
          }
        } else if panel == .note, confirmSave, let lesson {
          VStack(alignment: .leading, spacing: 10) {
            Text(reviewing == nil ? "收藏这条表达" : "复制到本机表达本").font(.headline)
            ScrollView {
              Text(lesson.text(reviewing?.from ?? source) + "\n" + lesson.text(learningLanguage))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if reviewing == nil {
              Toggle("同时加入表达本", isOn: $copyToApp).font(.subheadline.weight(.medium))
            }
            Text(
              copyFailed
                ? "暂时无法复制，请稍后重试。" : copyToApp ? "仅复制上面的内容到本机 App，两边独立复习。" : "只保存在键盘，随时可以移除。"
            )
            .font(.caption)
            HStack {
              Button {
                panel = reviewing == nil || directReview ? .keys : .cards
              } label: {
                Text("取消").pill(height: 44)
              }
              Button {
                if copyToApp {
                  let card = Card(lesson, from: reviewing?.from ?? source, to: learningLanguage)
                  guard NotebookInbox.enqueue(card) else {
                    copyFailed = true
                    return
                  }
                  copiedID = card.id
                }
                if reviewing == nil && !store.saved(lesson) { store.toggle(lesson) }
                panel = reviewing == nil || directReview ? .keys : .cards
              } label: {
                Text(reviewing == nil ? "确认收藏" : "确认复制").pill(true, height: 44)
              }
            }
          }.padding()
        } else if panel == .note {
          // Predictions can occupy the toolbar. The study view keeps the
          // same choices available without replacing the input candidates.
          if reviewing == nil, quiz == nil, hasWordChoices {
            lessonChoices.padding(.horizontal, 12)
          }
          StudyPanel(
            lesson: lesson, source: reviewing?.from ?? source, target: learningLanguage,
            player: speaker,
            colors: colors, quiz: $quiz, nextReview: nextReview, append: appendAction,
            practice: reviewing == nil && !disabled
              ? { plan in
                drill = plan
                panel = .drill
              } : nil
          ) {
            panel = reviewing == nil || directReview ? .keys : .cards
          }
        } else {
          details.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if panel == .keys {
          HStack(spacing: 0) {
            if let advance = typing.advance {
              key("", system: "globe", label: "下一个键盘", action: advance).frame(width: 42)
            }
            key(symbols ? (chinese && typing.nineKeys ? "9键" : "ABC") : "123") {
              symbols.toggle()
              capsLock = false
              shift = false
            }.frame(width: 49)
            if !typing.canSwitchDirection {
              key("", system: "xmark", label: "清空组词") { typing.cancelComposition() }.frame(
                width: 46)
            } else {
              key(chinese ? "英" : "中") {
                if inlineEnglish { inlineEnglish = false } else { store.source = source.other }
                capsLock = false
                shift = false
                symbols = false
              }.frame(width: 46)
            }
            if typing.advance == nil && !symbols { punctuationKey(chinese ? "，" : ",") }
            spaceKey
            if !symbols { punctuationKey(chinese ? "。" : ".") }
            key(
              gliding
                ? (glideChoices.isEmpty ? "取消" : "选词")
                : typing.pinyin.isEmpty ? field.returnTitle : typing.containsDigits ? "选词" : "原拼",
              role: .action
            ) {
              if gliding {
                acceptFirstGlide()
              } else if typing.containsDigits {
                typing.space()
              } else {
                typing.confirmLiteral()
              }
              panel = .keys
            }.frame(width: 72)
          }.frame(height: 51)
        }
      }
    }
    .padding(.horizontal, 3).padding(.bottom, 4)
    .background(colors.base).foregroundStyle(colors.ink).buttonStyle(.plain)
    .dynamicTypeSize(.medium ... .large)
    .environment(
      \.colorScheme,
      wardrobe.custom || ![KeyboardSkin.cobalt, .porcelain, .mint].contains(wardrobe.skin)
        ? (KeyboardDesign.darkText(on: wardrobe.design.background) ? .light : .dark)
        : field.appearance ?? scheme
    )
    .onChange(of: allowsGlide) { _, enabled in if !enabled { cancelGlide() } }
    .onChange(of: inlineEnglish) { _, _ in cancelGlide() }
    .onDisappear {
      cancelGlide()
      copiedID = nil
      repairs = []
      inlineEnglish = false
      ai.cancel()
      speaker.stop()
    }
    .onChange(of: quiz?.firstOutcome) { _, outcome in
      guard let outcome, let lesson, !disabled else { return }
      if let linkedReminder {
        nextReview = store.record(outcome, for: linkedReminder, practicing: lesson)
      } else if let saved = reviewing ?? store.existing(lesson) {
        store.record(outcome, for: saved)
      }
    }
    .onChange(of: panel) { _, newPanel in
      if newPanel != .drill { drill = nil }
      if newPanel != .ai { ai.cancel() }
      if newPanel != .tutor {
        tutorInput = nil
        savedFocus = nil
      }
      if newPanel != .note {
        linkedReminder = nil
        nextReview = nil
        directReview = false
        confirmSave = false
        reviewing = nil
        quiz = nil
        speaker.stop()
      }
    }
    .onChange(of: token) { _, _ in
      cancelGlide()
      ai.cancel()
      speaker.stop()
      quiz = nil
      resolved = nil
      linkedReminder = nil
      nextReview = nil
      generated = []
      reviewing = nil
      confirmSave = false
      unavailable = false
      repairs = []
      completions = []
      if typing.canRestoreCompact && typing.sentence != nil
        && (panel == .keys || panel == .expanded)
      {
        panel = .sentence
      } else if panel != .tools && panel != .typingOptions {
        panel = .keys
      }
      revealed = false
      let known = typing.suggestions(from: source)
      let items = typing.pinyin.isEmpty ? store.includingSavedFocuses(known) : known
      selected = preferredIndex(in: items)
    }
    .onChange(of: selected) { _, _ in
      revealed = false
      confirmSave = false
      speaker.stop()
    }
    .task(id: typing.review?.revision) {
      guard let receipt = typing.review else { return }
      do { try await Task.sleep(until: receipt.expires, clock: .continuous) } catch { return }
      typing.expireReview(at: receipt.revision)
      if panel == .reselect { panel = .keys }
    }
    .task(id: reviewError) {
      guard reviewError != nil else { return }
      do { try await Task.sleep(for: .seconds(2)) } catch { return }
      reviewError = nil
    }
    .task(id: token) { await refresh() }
    .task(id: typing.revision) {
      guard let query = typing.repairQuery() else { return }
      do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
      let results = await RepairWorker.shared.suggestions(query)
      guard !Task.isCancelled, typing.repairQuery() == query else { return }
      repairs = results
    }
    .task(id: deleting) {
      guard deleting, !gliding else { return }
      try? await Task.sleep(for: .milliseconds(450))
      while !Task.isCancelled && deleting {
        typing.backspace()
        try? await Task.sleep(for: .milliseconds(95))
      }
    }
  }

  private var strip: some View {
    let composing = chinese && !symbols && panel == .keys
    let replacements = composing ? typing.compactShortcuts : []
    let endings =
      composing && typing.wordSwitches.isEmpty && replacements.isEmpty
      ? typing.keyedPredictions : []
    return HStack(spacing: 0) {
      Button {
        panel = panel == .languages ? .keys : .languages
      } label: {
        HStack(spacing: 4) {
          Text(String((reviewing?.from ?? source).name.prefix(1)))
          Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold))
          Text(String(learningLanguage.name.prefix(1)))
          Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
        }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 10)
          .frame(height: 30).foregroundStyle(colors.inverse)
          .background(colors.accent, in: Capsule()).frame(height: 48)
      }.accessibilityLabel("学习语言，\(source.name)到\(target.name)")
      if let reviewError, typing.pinyin.isEmpty && panel == .keys {
        Text(reviewError).font(.footnote).frame(maxWidth: .infinity)
      } else if gliding {
        Label(glideHint, systemImage: "scribble")
          .font(.subheadline.weight(.medium)).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 12)
      } else if !endings.isEmpty {
        let revision = typing.revision
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(endings, id: \.self) { phrase in
              Button {
                typing.acceptKeyedPrediction(phrase, at: revision)
              } label: {
                Label(phrase, systemImage: "arrow.turn.down.right")
                  .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                  .padding(.horizontal, 10).frame(height: 28)
                  .background(colors.cap, in: Capsule())
                  .padding(.bottom, 14).frame(height: 46).contentShape(Rectangle())
              }.accessibilityLabel("接着输入" + phrase)
                .accessibilityHint("仅追加这一段")
            }
          }.frame(minHeight: 46)
        }.id(revision)
          .overlay(alignment: .bottom) {
            HStack(spacing: 5) {
              Text(typing.pinyin).lineLimit(1).truncationMode(.middle)
              if endings.count > 1 {
                Text("· 左滑选续写").fixedSize()
              }
            }
            .font(.caption2.monospacedDigit()).opacity(0.76).padding(.bottom, 2)
            .allowsHitTesting(false).accessibilityHidden(true)
          }.padding(.horizontal, 6)
      } else if !replacements.isEmpty {
        let revision = typing.revision
        let dual = replacements.count > 1
        HStack(spacing: 4) {
          ForEach(replacements) { change in
            Button {
              typing.replaceCompact(change, at: revision)
            } label: {
              HStack(spacing: dual ? 2 : 6) {
                Text(change.original).foregroundStyle(colors.ink.opacity(0.8))
                Image(systemName: "arrow.right").font(.system(size: dual ? 10 : 12, weight: .bold))
                Text(change.text).fontWeight(.semibold).padding(.horizontal, dual ? 5 : 9).frame(
                  height: 27
                )
                .background(colors.cap, in: Capsule())
              }.font(dual ? .footnote : .subheadline).lineLimit(1).minimumScaleFactor(0.72)
                .padding(.bottom, 14).frame(maxWidth: .infinity, minHeight: 46).contentShape(
                  Rectangle())
            }.accessibilityLabel("将" + change.original + "换成" + change.text)
              .accessibilityHint("只修改简拼草稿")
          }
        }.padding(.horizontal, 5)
          .overlay(alignment: .bottom) {
            Text(typing.compositionLabel).font(.caption2.monospacedDigit()).opacity(
              0.74
            )
            .lineLimit(1).truncationMode(.middle).padding(.bottom, 2).allowsHitTesting(false)
          }
      } else if panel == .keys && !typing.wordSwitches.isEmpty
        && typing.caret == typing.pinyin.count
      {
        ReadingSwitches(typing: typing, colors: colors)
      } else {
        Button {
          if panel == .note {
            panel = .keys
          } else if typing.sentence != nil, panel == .keys {
            panel = .sentence
          } else if shouldRecall {
            revealed = true
          } else if !disabled && lesson != nil {
            panel = .note
          } else {
            panel = .languages
          }
        } label: {
          Group {
            if panel == .note {
              HStack(spacing: 8) {
                Image(systemName: quiz != nil ? "text.badge.checkmark" : "waveform")
                  .symbolEffect(.variableColor, isActive: speaker.speaking)
                Text(
                  confirmSave
                    ? (reviewing == nil ? "收藏到键盘" : "加入表达本")
                    : quiz != nil
                      ? (linkedReminder == nil ? "遮词练习" : "熟词新句")
                      : (hasWordChoices && reviewing == nil ? "局部听读" : "听读")
                        + (lesson.map { " · " + $0.intent } ?? "")
                )
                .font(.subheadline.weight(.medium))
              }
            } else if panel == .keys && typing.pinyin.count == Pinyin.maxInput {
              Text("已到 160 键，先选词再继续").font(.subheadline.bold())
            } else if panel == .keys && typing.compactMode {
              VStack(alignment: .leading, spacing: 1) {
                Text(typing.bestReading.isEmpty ? "简拼 · 继续输入" : typing.bestReading)
                  .font(.subheadline.bold()).lineLimit(1).truncationMode(.head)
                Text(
                  typing.containsDigits
                    ? typing.compositionLabel.uppercased() : typing.compositionLabel
                ).font(.caption.monospacedDigit()).lineLimit(1)
                  .truncationMode(.middle).opacity(0.76)
              }
            } else if panel == .keys, let sentence = typing.sentence,
              typing.caret == typing.pinyin.count
            {
              Text(sentence.parts.map(\.spelling).joined(separator: " ")).font(
                .subheadline.monospaced()
              )
              .lineLimit(2).truncationMode(.head)
            } else if typing.containsDigits
              && (lesson == nil || typing.chosenReading != nil
                || typing.caret != typing.pinyin.count)
            {
              VStack(alignment: .leading, spacing: 1) {
                Text(
                  typing.chosenReading ?? (typing.bestReading.isEmpty ? "选择候选" : typing.bestReading)
                )
                .font(.headline).lineLimit(1)
                Text(
                  typing.containsDigits
                    ? typing.compositionLabel.uppercased() : typing.compositionLabel
                ).font(.caption.monospacedDigit()).opacity(0.77)
                  .lineLimit(1).truncationMode(.middle)
              }
            } else if !typing.pinyin.isEmpty
              && (typing.caret != typing.pinyin.count || lesson == nil)
            {
              Text(typing.compositionLabel).font(
                .system(size: 16, weight: .medium, design: .monospaced)
              )
              .lineLimit(2).truncationMode(.middle)
            } else if let lesson, wideTranslation {
              Phrase(lesson: lesson, lang: target, hidden: shouldRecall, marker: colors.marker)
                .font(.system(size: 17, weight: .semibold, design: .rounded)).lineLimit(2)
            } else if let lesson, !disabled {
              VStack(alignment: .leading, spacing: 2) {
                Phrase(lesson: lesson, lang: target, hidden: shouldRecall, marker: colors.marker)
                  .font(.system(size: target == .en ? 18 : 16, weight: .medium)).lineLimit(1)
                if !shouldRecall, let pair = lesson.personal {
                  Text(lessonCaption(pair))
                    .lineLimit(1).font(.caption.weight(.medium)).foregroundStyle(
                      colors.ink.opacity(0.78))
                } else if !shouldRecall, let reading = lesson.reading(target) {
                  Text(reading).font(.system(size: 13)).lineLimit(1).foregroundStyle(
                    colors.ink.opacity(0.78))
                }
              }
            } else {
              Text(guide).font(.system(size: 14)).foregroundStyle(colors.ink.opacity(0.8))
            }
          }.lineLimit(2).minimumScaleFactor(0.79)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }.padding(.leading, 10)
      }
      if panel == .note, reviewing == nil, !confirmSave, quiz == nil, typing.pinyin.isEmpty,
        let lesson, lesson.allowsSelection(in: target)
      {
        Button {
          panel = .focus
        } label: {
          Image(systemName: "highlighter").frame(width: 40, height: 44)
        }.accessibilityLabel("选重点")
      }
      if let choice = typing.choices.first, typing.canExpandCompact(choice),
        panel == .keys
      {
        let revision = typing.revision
        Button {
          typing.expandCompact(choice, at: revision)
        } label: {
          Text("改词").font(.subheadline.bold()).frame(width: 52, height: 31)
            .background(colors.accent, in: Capsule()).foregroundStyle(colors.inverse).frame(
              height: 44)
        }.accessibilityLabel("修改简拼首选")
      } else if typing.sentence != nil && panel == .keys {
        Button {
          panel = .sentence
        } label: {
          Text("改词").font(.subheadline.bold()).frame(width: 52, height: 31)
            .background(colors.accent, in: Capsule()).foregroundStyle(colors.inverse).frame(
              height: 44)
        }
      }
      if !gliding && typing.pinyin.isEmpty && !wideTranslation {
        studyActions
      }
      if panel == .keys && chinese && !symbols && !typing.nineKeys && !typing.canUndoCompactChange
        && repairs.isEmpty
      {
        Button {
          typing.nineKeys = true
          capsLock = false
          shift = false
        } label: {
          Image(systemName: "square.grid.3x3.fill").font(.system(size: 16))
            .frame(width: 36, height: 44)
        }.accessibilityLabel("切换到九宫格")
      }
      if panel == .keys && typing.review != nil && chinese && !symbols && !gliding {
        Button {
          panel = .reselect
        } label: {
          Text("重选").font(.subheadline.bold()).frame(width: 49, height: 31)
            .background(colors.cap, in: Capsule()).frame(width: 54, height: 44)
        }.accessibilityLabel("重选刚刚上屏的文字")
      } else if panel == .keys && typing.canUndoCompactChange {
        let revision = typing.revision
        Button {
          typing.undoCompactChange(at: revision)
        } label: {
          Image(systemName: "arrow.uturn.backward.circle.fill").font(.title2).frame(
            width: 44, height: 44)
        }.accessibilityLabel("撤销简拼换词")
      } else if panel == .keys && typing.canRestoreCompact {
        Button("还原") { typing.restoreCompact() }.font(.subheadline.bold()).frame(
          width: 47, height: 44
        ).accessibilityLabel("还原简拼")
      } else if panel == .keys && !nine && typing.fixedReading != nil {
        Button("解锁") { typing.releaseReading() }.frame(width: 48, height: 44).accessibilityLabel(
          "解除固定读音")
      } else if panel == .keys && typing.undoSpelling != nil {
        Button {
          typing.undoRepair()
        } label: {
          Image(systemName: "arrow.uturn.backward.circle.fill").font(.title2).frame(
            width: 42, height: 44)
        }.accessibilityLabel("撤销纠错")
      } else if panel == .keys && !nine && !symbols && chinese && typing.canToggleCompact {
        Button {
          typing.toggleCompact()
        } label: {
          Text(typing.compactMode ? "普通" : "简拼").font(.subheadline.bold()).frame(
            width: 48, height: 31
          )
          .background(colors.cap, in: Capsule()).frame(width: 53, height: 44)
        }
        if !repairs.isEmpty { repairButton }
      } else if panel == .keys && !repairs.isEmpty {
        repairButton
      } else {
        Button {
          panel = panel == .style ? .keys : .style
        } label: {
          Image(systemName: "paintpalette").font(.system(size: 19)).frame(width: 42, height: 48)
        }.accessibilityLabel("键盘样式")
      }
    }
    .padding(.leading, 9).padding(.trailing, 2)
    .frame(height: 48)
    .background(colors.strip, in: RoundedRectangle(cornerRadius: 15))
    .padding(.horizontal, 5).padding(.top, 4)
  }

  private var repairButton: some View {
    let double = repairs.first?.edits.count == 2
    return Button {
      guard let first = repairs.first, first.query == typing.repairQuery() else { return }
      panel = .repair
    } label: {
      Text(double ? "纠两处" : "纠错").font(.footnote.bold()).lineLimit(1).minimumScaleFactor(0.8)
        .frame(width: 48, height: 31)
        .background(colors.cap, in: Capsule()).frame(height: 44)
    }.accessibilityLabel(double ? "查看两处拼音纠错" : "查看纠错建议")
  }

  private func lessonCaption(_ pair: PersonalLesson) -> String {
    if pair.kind != .word { return pair.focus + " · " + (pair.meaning ?? pair.kind.rawValue) }
    if pair.original == typing.recent { return pair.original + " · " + (pair.reading ?? "词义") }
    let kind = pair.focus.contains(" ") ? "局部短语" : "局部词义"
    let count = hasWordChoices ? "  \(selected + 1)/\(lessons.count)" : ""
    return kind + " · " + pair.original + count
  }

  private var wideTranslation: Bool {
    guard panel == .keys, let pair = lesson?.personal else { return false }
    return pair.kind != .word
  }

  @ViewBuilder private var studyActions: some View {
    if panel == .keys && !confirmSave && quiz == nil && !disabled && !shouldRecall && lesson != nil
    {
      Button {
        panel = .note
        speaker.play(
          .sentence, text: lesson?.text(learningLanguage) ?? "", language: learningLanguage)
      } label: {
        Image(systemName: speaker.mode == .sentence ? "stop.fill" : "speaker.wave.2.fill")
          .font(.system(size: 15, weight: .medium)).frame(width: 33, height: 33)
          .foregroundStyle(colors.ink).background(colors.marker, in: Circle()).frame(
            width: 40, height: 40)
      }.accessibilityLabel(
        speaker.mode == .sentence ? "停止朗读" : lesson?.personal?.kind == .word ? "听当前表达" : "听整句")
    }
    if let lesson, !disabled, typing.pinyin.isEmpty, quiz == nil, reviewing == nil, !confirmSave {
      Button {
        revealed = true
        if !store.saved(lesson) {
          copyToApp = false
          copyFailed = false
          confirmSave = true
          panel = .note
        } else {
          store.toggle(lesson)
        }
      } label: {
        Image(systemName: store.saved(lesson) ? "bookmark.fill" : "bookmark")
          .frame(width: 40, height: 40)
      }.accessibilityLabel(store.saved(lesson) ? "取消收藏" : "收藏当前表达")
    }
  }

  private var toolbar: some View {
    HStack(spacing: 0) {
      if let text = typing.translationInput(at: typing.revision) {
        let input = LearningRequest(text, from: source, to: target)
        Button {
          if let lesson, lesson.text(source) == text, store.saved(lesson),
            lesson.segments(target).1.count <= 80
          {
            savedFocus = lesson.segments(target).1
          }
          let saved = lesson.flatMap { $0.text(source) == text ? store.existing($0) : nil }
          coachingDepth = store.coachingDepth(for: input, card: saved)
          tutorInput = input
          panel = .tutor
        } label: {
          Text("AI 私教").font(.system(size: 13, weight: .bold, design: .rounded))
            .frame(width: 61, height: 30).background(colors.accent, in: Capsule())
            .foregroundStyle(colors.inverse).frame(width: 65, height: 41)
        }
        Button {
          previewTranslation(input)
        } label: {
          Image(systemName: "translate").frame(width: 37, height: 41)
        }.accessibilityLabel("AI 翻译")
      }
      if !typing.pinyin.isEmpty {
        candidates
      } else if let reminder, let lesson {
        Button {
          practiceCurrent(
            .init(lesson.text(source), from: source, to: target), reminder: reminder)?()
        } label: {
          Label(
            reminder.related ? "熟词新句" : reminder.needsWork ? "再练一次" : "到期练习",
            systemImage: "play.fill"
          )
          .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
          .frame(maxWidth: .infinity, minHeight: 32)
          .background(colors.cap, in: Capsule())
        }
        Button {
          revealed = true
        } label: {
          Text("揭晓").frame(minWidth: 50, minHeight: 41)
        }
      } else if dismissedPredictions != typing.revision && !typing.predictions.isEmpty {
        continuationBar
      } else if !completions.isEmpty && (lesson == nil || lesson?.personal?.kind == .word) {
        let version = typing.revision
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 5) {
            ForEach(completions, id: \.self) { word in
              Button {
                typing.complete(word, at: version)
              } label: {
                Text(word).font(.subheadline.weight(.medium)).padding(.horizontal, 12)
                  .frame(height: 31).background(colors.cap, in: Capsule()).frame(height: 41)
              }.accessibilityLabel("补全" + word)
            }
          }
        }.id(version)
      } else if lessons.count == 1, let pair = lesson?.personal,
        pair.kind == .pattern, let meaning = pair.meaning, wideTranslation
      {
        Button {
          panel = .note
        } label: {
          HStack(spacing: 4) {
            Text(meaning).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: "chevron.right").font(.caption2.bold())
          }.font(.subheadline.weight(.semibold))
            .padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 31)
            .background(colors.cap, in: Capsule()).frame(height: 41)
        }.accessibilityLabel("学习" + pair.focus + "，" + meaning)
        studyActions
      } else if lessons.contains(where: { $0.personal != nil }) {
        lessonChoices
        if wideTranslation { studyActions }
      } else if lessons.count > 1 {
        ForEach(Array(lessons.enumerated()), id: \.element.id) { i, entry in
          Button {
            selected = i
          } label: {
            Text(entry.intent).fontWeight(i == selected ? .semibold : .regular)
              .frame(maxWidth: .infinity, minHeight: 29)
              .background(i == selected ? colors.cap : .clear, in: Capsule())
              .frame(height: 41).contentShape(Rectangle())
          }.accessibilityAddTraits(i == selected ? .isSelected : [])
        }
      } else {
        Button {
          panel = .cards
          masked = true
        } label: {
          Image(systemName: "book.closed").frame(width: 44, height: 41)
        }.accessibilityLabel("键盘收藏")
        ForEach(
          chinese ? ["，", "。", "？", "！", "…"] : [",", ".", "?", "!", "'"], id: \.self
        ) { symbol in
          Button {
            typing.type(symbol, composing: false)
          } label: {
            Text(symbol).font(.system(size: 18, weight: .medium))
              .offset(
                x: source == .zh && symbol != "…" ? 4 : 0,
                y: symbol == "，" || symbol == "。" ? -3 : 0
              )
              .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
          }
        }
      }
      if typing.pinyin.isEmpty {
        Button {
          panel = .tools
        } label: {
          Image(systemName: "square.grid.2x2").font(.system(size: 16)).frame(
            width: 44, height: 41)
        }.accessibilityLabel("键盘工具")
      }
    }.padding(.horizontal, 6).font(.system(size: 14)).frame(height: 41)
  }

  private var hasWordChoices: Bool {
    lessons.count > 1 && lessons.allSatisfy { $0.personal?.kind == .word }
  }

  private var lessonChoices: some View {
    let ticket = token
    return ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 5) {
        ForEach(Array(lessons.enumerated()), id: \.element.id) { i, entry in
          Button {
            guard ticket == token, lessons.indices.contains(i), lessons[i].id == entry.id else {
              return
            }
            selected = i
          } label: {
            Text(
              entry.intent
                + (wideTranslation && selected == i
                  ? entry.personal?.meaning.map { " · " + $0 } ?? "" : "")
            )
            .font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: 205)
            .padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(i == selected ? colors.inverse : colors.ink)
            .background(i == selected ? colors.accent : colors.cap, in: Capsule())
          }
          .accessibilityLabel("学习" + entry.intent)
          .accessibilityAddTraits(i == selected ? .isSelected : [])
          .accessibilityHint("切换学习重点，保留输入内容")
        }
      }.frame(height: 41)
    }.id(lessons.first?.id)
      .frame(height: 41)
  }

  private var continuationBar: some View {
    let version = typing.revision
    let words = typing.predictions
    return HStack(spacing: 3) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 5) {
          ForEach(words, id: \.self) { word in
            Button {
              typing.predict(word, at: version)
            } label: {
              Text(word).font(.system(size: 16, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 11).frame(minHeight: 31)
                .background(colors.cap, in: RoundedRectangle(cornerRadius: 10)).frame(height: 41)
            }.accessibilityLabel("联想输入" + word)
          }
        }
      }.id(version)
      Button {
        panel = .chain
      } label: {
        Text("接龙").font(.footnote.bold()).frame(width: 42, height: 31)
          .background(colors.marker, in: RoundedRectangle(cornerRadius: 10)).frame(height: 41)
      }.accessibilityLabel("打开联想接龙")
      Button {
        dismissedPredictions = version
      } label: {
        Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).frame(
          width: 32, height: 41)
      }.accessibilityLabel("收起联想")
    }
  }

  private var candidates: some View {
    HStack(spacing: 4) {
      Button {
        typing.confirmLiteral()
      } label: {
        let showingPinyin = typing.caret != typing.pinyin.count || lesson == nil
        Text(
          typing.containsDigits
            ? (showingPinyin ? "数字" : typing.pinyin) : showingPinyin ? "原拼" : typing.pinyin
        ).font(.system(size: 15, weight: .medium))
          .lineLimit(1).truncationMode(.head).padding(.horizontal, 7)
          .frame(height: 40).foregroundStyle(colors.ink.opacity(0.8))
      }.frame(maxWidth: typing.caret != typing.pinyin.count || lesson == nil ? 55 : 96)
        .accessibilityLabel("按原样输入" + typing.pinyin)
      Divider().frame(height: 18)
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(spacing: 0) {
          ForEach(typing.choices, id: \.self) { candidate in
            Button {
              typing.select(candidate)
            } label: {
              HStack(spacing: 5) {
                if candidate.text.count > 15 && typing.hints[candidate] == .sentence {
                  let preview = (typing.sentence ?? typing.compactPaths.first).flatMap {
                    $0.text == candidate.text ? $0.twoLines : nil
                  }
                  Text(preview ?? candidate.text).font(
                    .system(
                      size: 15, weight: candidate == typing.choices.first ? .semibold : .regular)
                  )
                  .fixedSize(horizontal: true, vertical: true)
                  .multilineTextAlignment(.leading).accessibilityLabel(candidate.text)
                } else {
                  Text(candidate.text).lineLimit(1).font(
                    .system(
                      size: candidate.text.count > 12 ? 16 : 18,
                      weight: candidate == typing.choices.first ? .semibold : .regular))
                }
                if candidate == typing.preferredNineKey {
                  Text("常选").font(.caption2.bold()).foregroundStyle(colors.accent)
                } else if let hint = typing.hints[candidate], hint != .sentence,
                  candidate == typing.choices.first || hint.needsConfirmation
                {
                  Text(hint.title).font(.system(size: 12, weight: .medium)).opacity(0.78).lineLimit(
                    1)
                }
              }
              .padding(.horizontal, 11).frame(minWidth: 44, minHeight: 32)
              .background(candidate == typing.choices.first ? colors.cap : .clear, in: Capsule())
              .frame(height: 41).contentShape(Rectangle())
            }
          }
        }
      }.id(
        typing.pinyin + (typing.compactMode ? "quick" : "") + (typing.chosenReading ?? "")
          + (typing.englishOnly ? "abc" : ""))
      if !typing.choices.isEmpty {
        Button {
          panel = .expanded
        } label: {
          Image(systemName: "chevron.down").frame(width: 38, height: 41)
        }.accessibilityLabel("展开候选")
      }
    }
  }

  private func practiceCurrent(_ input: LearningRequest, reminder: StudyStore.Reminder? = nil) -> (
    () -> Void
  )? {
    guard let item = lesson, item.text(source) == input.text, !disabled else { return nil }
    let id = token
    return {
      guard id == token else { return }
      linkedReminder = reminder?.related == true ? reminder : nil
      reviewing = store.existing(item)
      directReview = true
      revealed = true
      quiz = RecallQuiz(item, from: source, to: target)
      panel = .note
    }
  }

  private var appendAction: (() -> Void)? {
    let id = token
    guard reviewing == nil, quiz == nil, let item = lesson, !typing.truncated,
      let text = typing.translationInput(at: id.revision),
      item.text(source) == text, item.text(target).isSingleLineInput
    else { return nil }
    let translation = item.text(target)
    return {
      guard id == token else { return }
      typing.appendTranslation(translation, for: text, at: id.revision)
      panel = .keys
    }
  }

  private func previewTranslation(_ input: LearningRequest) {
    ai.prepare(input, networkAllowed: field.networkAllowed)
    panel = .ai
  }

  private var expanded: some View {
    let version = typing.revision
    return VStack(spacing: 6) {
      HStack {
        Text(typing.pinyin).lineLimit(1).truncationMode(.head).font(.headline)
        if typing.containsDigits && typing.hasEnglish {
          Button(typing.englishOnly ? "全部" : "只看英文") { typing.filterEnglish() }.frame(minHeight: 42)
        }
        Spacer()
        if typing.preferredNineKey != nil {
          Button("忘记这组偏好") { typing.forgetCurrentCode(at: version) }.font(.subheadline).frame(
            height: 42
          ).fixedSize()
        }
        Button("收起") { panel = .keys }.frame(minWidth: 50, minHeight: 42)
      }
      ScrollView {
        if typing.compactMode {
          VStack(spacing: 5) {
            ForEach(typing.choices, id: \.self) { candidate in
              HStack(spacing: 6) {
                Button {
                  if version == typing.revision { typing.select(candidate) }
                } label: {
                  Text(candidate.text).font(.headline).multilineTextAlignment(.leading)
                    .padding(.horizontal, 12).frame(
                      maxWidth: .infinity, minHeight: 44, alignment: .leading
                    )
                    .background(colors.cap, in: RoundedRectangle(cornerRadius: 12))
                }
                if typing.canExpandCompact(candidate) {
                  Button("改词") { typing.expandCompact(candidate, at: version) }
                    .font(.subheadline.bold()).frame(width: 52, height: 44)
                    .accessibilityLabel("修改" + candidate.text)
                }
              }
            }
          }
        } else {
          WordFlow {
            ForEach(typing.choices, id: \.self) { candidate in
              Button {
                typing.select(candidate)
              } label: {
                VStack(spacing: 1) {
                  Text(candidate.text).font(.title3)
                  if let hint = typing.hints[candidate] { Text(hint.title).font(.caption2) }
                }.padding(.horizontal, 12).frame(
                  minWidth: 48, minHeight: 44
                )
                .background(colors.cap, in: RoundedRectangle(cornerRadius: 10))
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }.padding(.horizontal, 10)
  }

  private func punctuationKey(_ symbol: String) -> some View {
    key(symbol, role: .space) { typing.type(symbol, composing: false) }.frame(width: 39)
  }

  private var spaceKey: some View {
    let title =
      gliding
      ? (glideChoices.isEmpty ? "返回" : "选首词") : typing.compactMode ? "简拼" : chinese ? "空格" : "space"
    return Button {
      if gliding { acceptFirstGlide() } else { typing.space() }
      panel = .keys
    } label: {
      Text(scrubbing ? "←  光标  →" : title).lineLimit(1).minimumScaleFactor(0.65)
    }.buttonStyle(
      KeyboardKeyStyle(
        design: wardrobe.design, role: .space, colors: colors, custom: wardrobe.custom)
    )
    .accessibilityHint("左右滑动移动光标")
    .highPriorityGesture(
      DragGesture(minimumDistance: 10, coordinateSpace: .global)
        .onChanged { gesture in
          let steps = Int(gesture.translation.width / 12)
          guard steps != cursorSteps else { return }
          scrubbing = true
          if typing.pinyin.isEmpty {
            typing.moveCursor(by: steps - cursorSteps)
          } else {
            typing.moveInComposition(by: steps - cursorSteps)
          }
          cursorSteps = steps
        }.onEnded { _ in
          cursorSteps = 0
          scrubbing = false
        })
  }

  private var deleteKey: some View {
    key("", system: "delete.left", label: "删除") {
      if gliding { cancelGlide() } else { typing.backspace() }
    }
    .simultaneousGesture(
      DragGesture(minimumDistance: 0).updating($deleting) { _, pressed, _ in pressed = true })
  }

  private func cancelGlide() {
    glideTask?.cancel()
    glideTask = nil
    glidePreview = nil
  }

  private func matchGlide(_ points: [CGPoint], width: CGFloat) {
    guard allowsGlide else { return }
    cancelGlide()
    let id = token
    let language: GlideLanguage = chinese ? .pinyin : .english
    let terms = typing.personalDictionary.entries
    glideTask = Task {
      let options = await GlideWorker.shared.choices(
        for: points, width: width, language: language, personal: terms)
      guard !Task.isCancelled else { return }
      glideTask = nil
      guard token == id, allowsGlide else { return }
      let choices = options.map { choice in
        guard language == .english && shift else { return choice }
        let text = capsLock ? choice.text.uppercased() : choice.text.capitalized
        return GlideChoice(text: text, spelling: choice.spelling)
      }
      glidePreview = GlidePreview(revision: id.revision, choices: choices)
    }
  }

  private func acceptFirstGlide() {
    if let choice = glideChoices.first { acceptGlide(choice) } else { cancelGlide() }
  }

  private func acceptGlide(_ choice: GlideChoice) {
    guard allowsGlide, let preview = glidePreview else { return }
    cancelGlide()
    typing.commitGlide(choice, from: preview)
    shift = capsLock
  }

  private var letters: some View {
    let rows =
      symbols
      ? [
        "1234567890", chinese ? "，。！？；：、（）" : "-/:;()$@\"",
        chinese ? "《》“”'…." : ".,?!'#&",
      ]
      : GlideLayout.rows
    return VStack(spacing: 0) {
      ForEach(0..<3) { i in
        HStack(spacing: 0) {
          if i == 2 {
            key(
              "",
              system: symbols ? "abc" : capsLock ? "capslock.fill" : shift ? "shift.fill" : "shift",
              label: symbols ? "字母" : capsLock ? "取消大写锁定" : "大写"
            ) {
              cancelGlide()
              if symbols {
                symbols = false
              } else if capsLock {
                capsLock = false
                shift = false
                lastShift = .distantPast
              } else if shift && Date().timeIntervalSince(lastShift) < 0.42 {
                capsLock = true
              } else {
                lastShift = .now
                shift.toggle()
              }
            }.frame(width: 48)
          }
          ForEach(Array(rows[i]), id: \.self) { char in
            let letter = shift ? String(char).uppercased() : String(char)
            key(letter, role: .letter) {
              if inlineEnglish && !symbols {
                typing.typeInlineLetter(letter)
              } else {
                typing.type(letter, composing: chinese && !symbols && (!shift || typing.mixedInput))
                if symbols, typing.review?.questionMark.isEmpty == false { symbols = false }
              }
              shift = capsLock
            }
          }
          if i == 2 {
            deleteKey.frame(width: 48)
          }
        }.padding(.horizontal, i == 1 ? 18 : 0)
      }
    }
  }

  private func key(
    _ text: String, system: String? = nil, label: String? = nil,
    role: KeyboardKeyStyle.Role = .function,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Group {
        if let system {
          Image(systemName: system).font(.system(size: 18))
        } else {
          Text(text)
        }
      }
    }.buttonStyle(
      KeyboardKeyStyle(design: wardrobe.design, role: role, colors: colors, custom: wardrobe.custom)
    )
    .accessibilityLabel(label ?? text)
  }

  private var details: some View {
    VStack(spacing: 8) {
      ScrollView {
        VStack(alignment: .leading, spacing: 5) {
          if panel == .languages {
            HStack {
              ForEach(Language.allCases.filter { $0 != source }) { lang in
                Button {
                  store.target = lang
                  panel = .keys
                } label: {
                  Text(lang.name).pill(target == lang, height: 42)
                }
              }
            }
            if unavailable {
              Text("在言外的 AI 设置中配置整句翻译。").font(.caption)
            }
            if source == .zh || source == .en {
              Button {
                panel = .typingOptions
              } label: {
                HStack {
                  Label("输入偏好", systemImage: "keyboard")
                  Spacer()
                  Text("滑行 · 联想 · 九宫格").font(.caption)
                  Image(systemName: "chevron.right").font(.caption)
                }.padding(.horizontal, 6).frame(minHeight: 38).contentShape(Rectangle())
              }.font(.subheadline.weight(.semibold))
            }
            Toggle("到期时，先遮住收藏的重点", isOn: $practiceSaved)
              .font(.subheadline).tint(Color.ink).padding(.horizontal, 4)
            if practiceSaved && source == .zh && target == .en {
              Toggle(isOn: $practiceRelated) {
                VStack(alignment: .leading, spacing: 3) {
                  Text("熟词新句").font(.subheadline.bold())
                  Text("新句遇到同一英文短语时，用新句复习，进度记回原收藏。").font(.caption)
                }
              }.tint(colors.accent).padding(.horizontal, 4)
            }
            HStack {
              Button {
                typing.paused.toggle()
                panel = .keys
              } label: {
                Text(typing.restricted ? "隐私输入" : disabled ? "恢复学习" : "暂停学习")
                  .frame(maxWidth: .infinity, minHeight: 40)
              }.disabled(typing.restricted)
              Button {
                panel = .cards
                masked = true
              } label: {
                Text("键盘收藏 · \(store.cards.count)").frame(maxWidth: .infinity, minHeight: 40)
              }
            }.font(.subheadline)
          } else if panel == .cards {
            if store.cards.isEmpty { Text("还没有收藏。看到喜欢的表达时，点右边的书签。") }
            ForEach(Card.prioritized(store.cards, at: .now)) { card in
              if let item = card.lesson {
                HStack {
                  Button {
                    reviewing = card
                    revealed = true
                    panel = .note
                  } label: {
                    VStack(alignment: .leading) {
                      Text(item.text(card.from) + " · " + card.to.name + " · " + card.status).font(
                        .caption
                      )
                      .foregroundStyle(colors.ink.opacity(0.8))
                      Phrase(lesson: item, lang: card.to, hidden: masked, marker: colors.marker)
                        .lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                  }
                  Spacer()
                  Button {
                    reviewing = card
                    revealed = true
                    quiz = RecallQuiz(item, from: card.from, to: card.to)
                    panel = .note
                  } label: {
                    Image(systemName: "play.circle").frame(width: 44, height: 44)
                  }.accessibilityLabel("练习这条")
                  Button {
                    reviewing = card
                    copyToApp = true
                    confirmSave = true
                    copyFailed = false
                    panel = .note
                  } label: {
                    Image(
                      systemName: copiedID == card.id ? "checkmark.circle.fill" : "books.vertical"
                    ).frame(width: 44, height: 44)
                  }.accessibilityLabel(copiedID == card.id ? "已复制到表达本" : "加入表达本")
                  Button {
                    store.remove(card)
                  } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                  }
                }
              }
            }
            if !store.cards.isEmpty { Button(masked ? "揭晓答案" : "遮住重点") { masked.toggle() }.pill() }
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      Button("返回键盘") { panel = .keys }.pill(true, height: 40)
    }.padding(.horizontal, 10).padding(.vertical, 4)
  }

  private func preferredIndex(in items: [Lesson]) -> Int {
    // A due word can be practiced after selection, but it must not
    // displace the latest expression from the current sentence.
    guard items.first?.personal?.kind != .word, practiceSaved, items.count > 1,
      let match = Card.dueMatch(items, cards: store.cards, from: source, to: target, at: .now)
    else { return 0 }
    return items.firstIndex(where: { $0.id == match.id }) ?? 0
  }

  @MainActor private func refresh() async {
    let id = token
    if !chinese, let prefix = typing.completionPrefix {
      let matches = await LearningEngine.shared.completions(for: prefix)
      guard id == token, !Task.isCancelled else { return }
      completions = matches
    }
    guard typing.suggestions(from: source).isEmpty,
      let request = typing.localRequest(at: id.revision, from: source, to: target)
    else { return }
    let items = await LearningEngine.shared.local(request, deferVocabulary: true)
    guard !Task.isCancelled, token == id, !disabled else { return }
    guard resolved != id || generated.isEmpty else { return }
    generated = store.personalized(items, for: request)
    selected = preferredIndex(in: generated)
    resolved = id
    unavailable = generated.isEmpty
  }
}
