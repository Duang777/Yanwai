import Foundation
import Observation

/// The only path to the host. Model completion alone never inserts or deletes text.
@MainActor @Observable
final class InputSession {
  private let dictionary: () -> Pinyin
  private let defaults: UserDefaults
  private(set) var revision = 0 {
    didSet { if review != nil { review = nil } }
  }
  private(set) var review: CommitReview?
  var endContextLength: () -> Int? = { nil }
  private(set) var applyingReview = false
  private(set) var recent = ""
  private(set) var pinyin = ""
  private let shortcutsDictionary: Pinyin?
  private let keypadIndex: KeypadIndex?
  private(set) var readings: [String] = []
  private(set) var chosenReading: String?
  private(set) var fixedReading: String?

  func releaseReading() {
    guard fixedReading != nil else { return }
    fixedReading = nil
    chosenReading = nil
    refreshChoices()
    revision += 1
  }

  /// Keep the user's original digits intact. Only lookup sees literal letters.
  private var lookupMask: String {
    guard let fixedReading else { return pinyin.lowercased() }
    return fixedReading + pinyin.dropFirst(fixedReading.count).lowercased()
  }
  private(set) var bestReading = ""
  private(set) var englishOnly = false
  var hasEnglish: Bool { hints.values.contains(.english) }
  func filterEnglish() {
    guard containsDigits && (englishOnly || hasEnglish) else { return }
    chosenReading = nil
    englishOnly.toggle()
    refreshChoices()
    revision += 1
  }
  private var spellings = [Candidate: String]()
  var containsDigits: Bool { pinyin.contains(where: \.isNumber) }
  var nineKeys: Bool {
    didSet { defaults.set(nineKeys, forKey: "nineKeys") }
  }
  var mixedSpacing: Bool {
    didSet {
      defaults.set(mixedSpacing, forKey: "mixedSpacing")
      refreshChoices()
    }
  }
  var mixedInput: Bool {
    didSet {
      defaults.set(mixedInput, forKey: "mixedInput")
      englishOnly = false
      refreshChoices()
    }
  }
  func chooseReading(_ key: String) {
    if fixedReading == key {
      releaseReading()
      return
    }
    guard readings.contains(key) else { return }
    englishOnly = false
    chosenReading = key == chosenReading ? nil : key
    refreshChoices()
    revision += 1
  }
  private(set) var undoSpelling: String?
  private var originalCaret = 0
  var repairEnabled: Bool {
    didSet {
      defaults.set(repairEnabled, forKey: "repairEnabled")
      revision += 1
    }
  }
  func repairQuery() -> RepairQuery? {
    guard preferredNineKey == nil, !compactMode, compactBackup == nil,
      fixedReading == nil,
      !disabled, !sensitiveContext, repairEnabled,
      undoSpelling == nil,
      pinyin.count >= 9, !englishOnly,
      chosenReading == nil, lockedWords.isEmpty, !pinyin.contains(where: \.isUppercase),
      !containsDigits || pinyin.allSatisfy(\.isNumber)
    else { return nil }
    if let first = choices.first, first.consumed == pinyin.count, let hint = hints[first],
      hint != .sentence
    {
      return nil
    }
    if let path = sentence ?? compactPaths.first,
      path.parts.contains(where: { personalizedTexts.contains($0.text) })
    {
      return nil
    }
    return RepairQuery(
      raw: pinyin, revision: revision,
      previousWord: predictionsEnabled ? conversation.previousWord(recent) : "")
  }

  func applyRepair(_ suggestion: RepairSuggestion) {
    guard repairQuery() == suggestion.query, suggestion.path.consumed == suggestion.corrected.count,
      suggestion.corrected.count <= Pinyin.maxInput, suggestion.corrected != pinyin
    else { return }
    let original = pinyin
    originalCaret = caret
    compose(suggestion.corrected, caret: suggestion.correctedCaret(originalCaret))
    undoSpelling = original
    compactPaths = []
    let path = suggestion.path
    let choice = Candidate(text: path.text, consumed: path.consumed)
    suggestions.choices.removeAll { $0.text == choice.text }
    suggestions.choices.insert(choice, at: 0)
    suggestions.hints[choice] = .sentence
    sentence = path
    wordSwitches = conversation.switches(for: path, mask: pinyin)
    bestReading = path.parts.map(\.spelling).joined(separator: " ")
  }

  func undoRepair() {
    if let original = undoSpelling { compose(original, caret: originalCaret) }
  }

  private let conversation: Conversation
  private(set) var personalDictionary = PersonalDictionary()
  private var personalizedTexts = Set<String>()
  @ObservationIgnored private var personalized: Conversation?
  private var activeModel: Conversation { disabled ? conversation : personalized ?? conversation }
  func reloadTerms(_ terms: PersonalDictionary) {
    guard personalDictionary != terms else { return }
    lockedWords = lockedWords.filter { !personalizedTexts.contains($0.value.text) }
    compactEdits = CompactEdits()
    compactModel = nil
    compactDecoder = SentenceDecoder(compact: true)
    compactLead = nil
    compactBackup = nil
    personalDictionary = terms
    personalizedTexts = Set(terms.entries.map(\.text))
    personalized = terms.entries.isEmpty ? nil : terms.augment(conversation)
    decoder = SentenceDecoder()
    refreshChoices()
    revision += 1
  }

  private func offerPersonalTerms(_ code: String) {
    guard !disabled, !englishOnly, chosenReading == nil, fixedReading == nil, lockedWords.isEmpty
    else { return }
    for value in personalDictionary.matches(code).reversed() {
      let candidate = Candidate(text: value, consumed: code.count)
      suggestions.choices.removeAll { $0.text == value }
      suggestions.choices.insert(candidate, at: 0)
      suggestions.hints[candidate] = .personal
      if containsDigits { bestReading = value }
    }
  }
  // Compact parsing is scoped to a single composition. Never reinterpret a
  // locked, filtered, or manually capitalized input without an explicit action.
  @ObservationIgnored private var compactModel: Conversation?
  @ObservationIgnored private var compactDecoder = SentenceDecoder(compact: true)
  private(set) var compactMode = false
  private var preferOrdinary = false
  private(set) var compactPaths = [SentencePath]()
  private(set) var compactLeads = [SentencePart]()
  private(set) var compactLead: SentencePart?
  private var compactEdits = CompactEdits()
  var canUndoCompactChange: Bool { compactMode && !compactEdits.isEmpty }
  var compactChanges: [CompactChange] {
    guard !compactPaths.isEmpty, caret == pinyin.count else { return [] }
    let options = CompactChange.options(compactPaths, includeOpening: !containsDigits).filter {
      change in
      guard let first = change.replacement.first, let last = change.replacement.last else {
        return false
      }
      if !containsDigits {
        return change.replacement.count == 1
          && conversation.isRelatedChoice(change.original, change.text)
      }
      let length = last.id + last.spelling.count - first.id
      return pinyin.utf8.dropFirst(first.id).prefix(length).allSatisfy { (50...57).contains($0) }
    }
    return options.sorted {
      CommitReview.distance(from: $0.original, to: $0.text)
        < CommitReview.distance(from: $1.original, to: $1.text)
    }
  }

  /// Prefer two independently actionable ambiguities. An alternate affecting
  /// the same range belongs in the editor, not a second shortcut.
  var compactShortcuts: [CompactChange] {
    let options = compactChanges
    if containsDigits, let top = compactPaths.first, let slot = conversation.appointment(top) {
      // These two alternatives are built against the current sentence.
      // Avoid offering unrelated homophones such as 下午 → 下雨.
      let clock = top.parts[slot.clock]
      let other = slot.otherClock(clock.text)
      return options.filter { change in
        guard change.replacement.count == 1 else { return false }
        if change.original == clock.text { return change.text == other }
        return change.original == slot.period && change.text == slot.otherPeriod
      }.sorted { $0.replacement[0].id < $1.replacement[0].id }
    }
    var picked = [CompactChange]()
    for change in options
    where change.replacement.count == 1
      && conversation.isRelatedChoice(change.original, change.text)
    {
      guard !picked.contains(where: { $0.replacement.first?.id == change.replacement.first?.id })
      else { continue }
      picked.append(change)
      if picked.count == 2 { break }
    }
    guard !picked.isEmpty else { return Array(options.prefix(1)) }
    return picked.sorted { $0.replacement[0].id < $1.replacement[0].id }
  }

  var ambiguousPositions: Set<Int> {
    Set(wordSwitches.map(\.id)).union(compactBackup?.focus ?? [])
  }

  func replaceCompact(_ change: CompactChange, at version: Int) {
    guard revision == version, compactChanges.contains(change),
      let path = compactPaths.first(where: { $0.text == change.target })
    else { return }
    // An explicit word lock continues in the editable compact mode.
    compactMode = true
    compactEdits.apply(change, path: path)
    refreshChoices()
    revision += 1
  }

  func undoCompactChange(at version: Int) {
    guard version == revision, canUndoCompactChange else { return }
    compactEdits.undo()
    refreshChoices()
    revision += 1
  }

  private var compactBackup: CompactExpansion?
  var canRestoreCompact: Bool { compactBackup != nil }
  func canExpandCompact(_ candidate: Candidate) -> Bool {
    guard let path = compactPaths.first(where: { $0.text == candidate.text }), path.parts.count > 1
    else { return false }
    return path.parts.reduce(0) {
      $0 + (compactModel?.primaryReading[$1.text]?.count ?? Pinyin.maxInput + 1)
    } <= Pinyin.maxInput
  }
  var canToggleCompact: Bool {
    compactMode
      || (abbreviations && fixedReading == nil && !disabled && pinyin.count >= 4 && !englishOnly
        && chosenReading == nil
        && lockedWords.isEmpty && undoSpelling == nil && !pinyin.contains(where: \.isUppercase))
  }

  func toggleCompact() {
    guard canToggleCompact else { return }
    compactMode.toggle()
    preferOrdinary = !compactMode
    compactLead = nil
    refreshChoices()
    revision += 1
  }

  func chooseCompactLead(_ lead: SentencePart, at version: Int) {
    guard compactMode, version == revision, compactLeads.contains(lead) else { return }
    compactLead = compactLead == lead ? nil : lead
    compactEdits.changeLead(length: compactLead?.spelling.count ?? 0)
    refreshChoices()
    revision += 1
  }

  private func decodeCompact(context: String) -> [SentencePath] {
    if compactModel == nil {
      compactModel = personalDictionary.augmentCompact(conversation.compactModel())
    }
    guard let model = compactModel else { return [] }
    var pinned = compactEdits.pins(in: model)
    if let lead = compactLead {
      pinned[0] = .init(
        text: lead.text, spelling: lead.spelling, tag: model.classes[lead.text] ?? "")
    }
    var paths = compactDecoder.paths(
      input: pinyin, context: context, model: model, dictionary: dictionary(),
      index: keypadIndex ?? .shared, pinned: pinned)
    if pinned.isEmpty { paths = model.timeQuestion(paths, mask: pinyin) }
    let prior = sensitiveContext || truncated ? "" : context
    var exact = ArrivalPlan.candidates(pinyin, after: prior, in: model, pinned: pinned)
    if exact.isEmpty {
      exact = WeatherPlan.candidates(pinyin, after: prior, in: model, pinned: pinned)
    }
    if !exact.isEmpty {
      let known = Set(exact.map(\.text))
      paths = Array((exact + paths.filter { !known.contains($0.text) }).prefix(8))
    }
    if let preview = compactEdits.preview {
      paths.removeAll { $0.text == preview.text }
      paths.insert(preview, at: 0)
      if paths.count > 8 { paths.removeLast() }
    }
    return model.diversifyCompact(paths, mask: pinyin, pinned: pinned)
  }

  // Let ordinary QWERTY typing surface whole abbreviated sentences without
  // replacing an exact word, a full pinyin sentence or an English selection.
  private func offerLetterSentence(context: String) {
    guard !preferOrdinary, !containsDigits, canToggleCompact, !compactMode, compactBackup == nil,
      (5...48).contains(pinyin.utf8.count), sentence == nil,
      !choices.contains(where: { $0.consumed == pinyin.count && hints[$0] == .english })
    else { return }
    if let first = choices.first, first.consumed == pinyin.count {
      guard hints[first] == .shortcut || hints[first] == .completion else { return }
    }
    let paths = decodeCompact(context: context)
    guard let first = paths.first, first.consumed == pinyin.count, first.parts.count >= 2,
      first.parts.contains(where: {
        $0.text.count > 1 && $0.spelling != conversation.primaryReading[$0.text]
      }),
      first.parts.filter({ $0.text.count > 1 }).count >= 2
        || ((3...4).contains(first.parts.count)
          && first.parts.first.map { conversation.classes[$0.text] == "who" } == true)
    else { return }
    compactPaths = paths
    let ordinary = suggestions
    publishCompactPaths()
    var seen = Set(choices.map(\.text))
    for item in ordinary.choices where seen.insert(item.text).inserted {
      suggestions.choices.append(item)
      suggestions.hints[item] = ordinary.hints[item]
    }
  }

  private func publishCompactPaths() {
    suggestions = PinyinSuggestions()
    var seen = Set<String>()
    if let compactLead {
      compactLeads = compactLeads.filter { lead in
        let prefix = String(pinyin.prefix(lead.spelling.count))
        return KeypadIndex.code(prefix) == KeypadIndex.code(lead.spelling)
          && NineKey.matches(lead.spelling, mask: prefix)
      }
      if !compactLeads.contains(compactLead) { compactLeads.insert(compactLead, at: 0) }
    } else {
      compactLeads = compactPaths.compactMap { path in
        guard let lead = path.parts.first, seen.insert(lead.text).inserted else { return nil }
        return lead
      }
    }
    for path in compactPaths {
      let candidate = Candidate(text: path.text, consumed: path.consumed)
      suggestions.choices.append(candidate)
      suggestions.hints[candidate] = .sentence
    }
    bestReading = compactPaths.first?.parts.map(\.spelling).joined(separator: " ") ?? ""
  }

  /// Expand a short reading into editable full-length spans, keeping every
  /// chosen word stable even where two full readings have the same digits.
  func expandCompact(_ choice: Candidate, at version: Int) {
    guard version == revision, choices.contains(choice), canExpandCompact(choice),
      let path = compactPaths.first(where: { $0.text == choice.text })
    else { return }
    var raw = ""
    var alternatives = [Int: [Conversation.Word]]()
    var focus = Set<Int>()
    var locks = [Int: Conversation.Word]()
    for part in path.parts {
      guard let spelling = compactModel?.primaryReading[part.text], spelling.count <= 20 else {
        return
      }
      let original = pinyin.dropFirst(part.id).prefix(part.spelling.count)
      alternatives[raw.count] = compactModel?.compactAlternatives(
        for: part, mask: String(original), paths: compactPaths)
      if !containsDigits || original.contains(where: \.isNumber),
        alternatives[raw.count]?.contains(where: {
          conversation.isRelatedChoice(part.text, $0.text)
        }) == true
      {
        focus.insert(raw.count)
      }
      locks[raw.count] = .init(
        text: part.text, spelling: spelling, tag: activeModel.classes[part.text] ?? "")
      raw += original.allSatisfy(\.isNumber) ? KeypadIndex.code(spelling) : spelling
    }
    guard raw.count <= Pinyin.maxInput else { return }
    compactBackup = CompactExpansion(
      input: pinyin, explicit: compactMode, caret: caret, lead: compactLead, leads: compactLeads,
      edits: compactEdits,
      alternatives: alternatives, candidates: Set(compactPaths.map(\.text)), focus: focus,
      wordPreferences: corrections(from: path))
    compactMode = false
    compactLead = nil
    pinyin = raw
    caret = raw.count
    lockedWords = locks
    refreshChoices()
    revision += 1
  }

  func restoreCompact() {
    guard let backup = compactBackup else { return }
    compactBackup = nil
    lockedWords.removeAll()
    pinyin = backup.input
    caret = backup.caret
    compactMode = backup.explicit
    compactLeads = backup.leads
    compactEdits = backup.edits
    compactLead = backup.lead
    refreshChoices()
    revision += 1
  }

  @ObservationIgnored private var decoder = SentenceDecoder()
  private(set) var sentence: SentencePath?
  private(set) var wordSwitches: [WordSwitch] = []
  private var lockedWords = [Int: Conversation.Word]()

  func switchWord(_ item: WordSwitch, to word: Conversation.Word, at version: Int) {
    guard revision == version, wordSwitches.contains(item), item.choices.contains(word) else {
      return
    }
    compactBackup = nil
    lockedWords[item.id] = word
    refreshChoices()
    revision += 1
  }

  var glideEnabled: Bool {
    didSet {
      defaults.set(glideEnabled, forKey: "glideEnabled")
      revision += 1
    }
  }
  var canGlide: Bool { glideEnabled && !disabled && pinyin.isEmpty }

  func commitGlide(_ choice: GlideChoice, from preview: GlidePreview) {
    guard canGlide, preview.revision == revision, preview.choices.contains(choice),
      choice.text.isSingleLineInput,
      choice.text.allSatisfy({ $0.isLetter || $0 == " " || $0 == "-" })
    else { return }
    let space =
      recent.last.map(MixedInput.latin) == true && choice.text.first.map(MixedInput.latin) == true
    commit((space ? " " : "") + choice.text, separating: true)
  }

  private var predictionMemory: PredictionMemory
  var preferredPairCount: Int { predictionMemory.picks.count }
  var rememberPairs: Bool {
    didSet {
      defaults.set(rememberPairs, forKey: "rememberPairs")
      if !rememberPairs { resetPairs() }
    }
  }
  func resetPairs() {
    predictionMemory.clear(defaults)
    revision += 1
  }
  private var ranking: PredictionMemory? { rememberPairs ? predictionMemory : nil }

  var predictionsEnabled: Bool {
    didSet {
      defaults.set(predictionsEnabled, forKey: "predictionsEnabled")
      refreshChoices()
      revision += 1
    }
  }
  var personalSuggestions: Bool {
    didSet {
      defaults.set(personalSuggestions, forKey: "personalSuggestions")
      revision += 1
    }
  }
  var predictions: [String] {
    guard !disabled, !sensitiveContext, !truncated, predictionsEnabled, pinyin.isEmpty else {
      return []
    }
    return conversation.next(
      recent, personal: personalSuggestions ? shortcuts : [], memory: ranking)
  }

  // Explicit continuation only. Never divert space, punctuation or learned
  // nine-key choices to a longer, partly untyped sentence.
  var keyedPrediction: String? { keyedPredictions.first }

  var keyedPredictions: [String] {
    guard !disabled, !sensitiveContext, predictionsEnabled, abbreviations, !truncated,
      !recent.isEmpty,
      !englishOnly, !compactMode, chosenReading == nil, fixedReading == nil,
      compactBackup == nil, lockedWords.isEmpty, undoSpelling == nil, caret == pinyin.count,
      (2...24).contains(pinyin.utf8.count),
      pinyin.utf8.allSatisfy({ (50...57).contains($0) })
        || pinyin.utf8.allSatisfy({ (97...122).contains($0) })
    else { return [] }
    return conversation.next(recent, personal: [], memory: ranking).filter { phrase in
      phrase != choices.first?.text && conversation.matchesContinuation(phrase, input: pinyin)
    }
  }

  func acceptKeyedPrediction(_ phrase: String, at version: Int) {
    guard revision == version else { return }
    let options = keyedPredictions
    guard options.contains(phrase), matchesHost(recent) else { return }
    insertPrediction(phrase, options: options)
  }

  func predictionDraft() -> PredictionDraft? {
    guard !predictions.isEmpty else { return nil }
    return PredictionDraft(
      revision: revision, original: recent, model: conversation,
      personal: personalSuggestions ? shortcuts : [], separate: mixedInput && mixedSpacing,
      memory: ranking)
  }

  func commitPrediction(_ draft: PredictionDraft) -> Bool {
    guard revision == draft.revision, recent == draft.original, !draft.steps.isEmpty,
      var current = predictionDraft()
    else { return false }
    for step in draft.steps { current.append(step) }
    guard current.steps == draft.steps, matchesHost(recent) else { return false }
    commit(current.suffix)
    return true
  }

  func predict(_ value: String, at version: Int) {
    guard revision == version else { return }
    let options = predictions
    guard options.contains(value), matchesHost(recent) else { return }
    insertPrediction(value, options: options)
  }

  private func isPrivatePrediction(_ value: String) -> Bool {
    personalizedTexts.contains(where: value.contains)
      || (personalSuggestions && shortcuts.contains(where: { $0.hasSuffix(value) }))
  }

  private func recordPrediction(_ value: String, after prefix: String) {
    if rememberPairs, !truncated, !isPrivatePrediction(value),
      let id = conversation.predictionID(value, after: prefix)
    {
      predictionMemory.record(row: id.row, column: id.column, defaults: defaults)
    }
  }

  private func reviewForPrediction(_ value: String, options: [String]) -> CommitReview? {
    guard !disabled, !sensitiveContext, !truncated, !recent.isEmpty,
      recent.allSatisfy(MixedInput.isHan) || conversation.sentenceSituation(recent) != nil,
      !personalizedTexts.contains(where: recent.contains),
      let length = endContextLength(), length >= recent.utf16.count
    else { return nil }
    // Only previously visible, bundled completions are safe to offer again.
    let bundled = conversation.next(recent, personal: [], memory: ranking)
    let eligible = options.filter {
      bundled.contains($0) && CommitReview.eligible($0) && !isPrivatePrediction($0)
        && recent.count + $0.count <= 80
    }
    guard eligible.contains(value) else { return nil }
    let alternatives = eligible.filter { $0 != value }.map {
      Candidate(text: $0, consumed: pinyin.count)
    }
    return CommitReview(
      origin: .continuation(previousPairs: ranking), revision: revision,
      hostLength: length, previous: recent, inserted: value, raw: pinyin, caret: caret,
      compact: false, alternatives: alternatives, spellings: [:], wordPreferences: [:],
      previousHabits: nil, previousMemory: nil)
  }

  private func insertPrediction(_ value: String, options: [String]) {
    let receipt = reviewForPrediction(value, options: options)
    if !pinyin.isEmpty { compose("") }
    recordPrediction(value, after: recent)
    let space =
      recent.last.map(MixedInput.latin) == true && value.first.map(MixedInput.latin) == true
    commit((space ? " " : "") + value, separating: true)
    publishReview(receipt)
  }

  private func replacements(for part: SentencePart) -> [Conversation.Word] {
    guard sentence?.parts.contains(part) == true else { return [] }
    let model = activeModel
    let lexicon = dictionary()
    let key = part.spelling
    var result = [Conversation.Word]()
    var seen = Set<String>()
    func add(_ text: String, _ spelling: String) {
      guard seen.insert(text).inserted else { return }
      result.append(.init(text: text, spelling: spelling, tag: model.classes[text] ?? ""))
    }
    add(part.text, key)
    for word in wordSwitches.first(where: { $0.part == part })?.choices ?? [] {
      add(word.text, word.spelling)
    }
    for word in compactBackup?.alternatives[part.id] ?? [] { add(word.text, word.spelling) }
    for text in lexicon.direct(key, limit: 2) { add(text, key) }
    for word in conversation.extended.matches(key, limit: 4) { add(word.text, word.spelling) }
    for text in conversation.related(part.text) {
      if let spelling = conversation.primaryReading[text] { add(text, spelling) }
    }
    var readings = [key]
    if containsDigits {
      let mask = String(lookupMask.dropFirst(part.id).prefix(key.count))
      readings += (keypadIndex ?? .shared).words("p" + KeypadIndex.code(key)).filter {
        NineKey.matches($0, mask: mask) && $0 != key
      }
    }
    for spelling in readings.prefix(8) {
      for word in model.readings[spelling] ?? [] { add(word.text, spelling) }
      for text in lexicon.direct(spelling, limit: 24) { add(text, spelling) }
    }
    return result
  }

  func alternatives(for part: SentencePart) -> [String] {
    replacements(for: part).map(\.text)
  }

  private func validatedEdits(_ parts: [SentencePart], at version: Int) -> [Int: Conversation.Word]?
  {
    guard revision == version, let original = sentence, parts.count == original.parts.count,
      original.consumed == pinyin.count
    else { return nil }
    var edits = [Int: Conversation.Word]()
    for (old, new) in zip(original.parts, parts) {
      guard old.id == new.id, old.spelling == new.spelling else { return nil }
      if old.text == new.text { continue }
      guard let word = replacements(for: old).first(where: { $0.text == new.text }) else {
        return nil
      }
      edits[old.id] = word
    }
    return edits
  }

  func confirmSentence(_ parts: [SentencePart], at version: Int) {
    guard let edits = validatedEdits(parts, at: version) else { return }
    let value = parts.map(\.text).joined()
    // Only a confirmed, same-code correction can teach the original code.
    // Changing an appointment to a new time must not bind unrelated keys.
    if !edits.isEmpty && acceptsHabits && canLearn(Candidate(text: value, consumed: pinyin.count)) {
      if let backup = compactBackup {
        if backup.input.utf8.allSatisfy({ (50...57).contains($0) }),
          backup.candidates.contains(value)
        {
          habits.record(
            backup.input, compact: true, choice: value, filteredPath: nil,
            word: backup.wordPreferences[value], defaults: defaults)
        }
      } else if choices.contains(Candidate(text: value, consumed: pinyin.count)) {
        habits.record(pinyin, compact: false, choice: value, filteredPath: nil, defaults: defaults)
      }
    }
    compose("")
    commit(value, separating: true)
  }

  /// Rebuild only edited spans. Keep exact masks for homophones and rebase
  /// any earlier locks when the replacement needs more or fewer keys.
  @discardableResult
  func continueSentence(_ parts: [SentencePart], at version: Int) -> Bool {
    guard let edits = validatedEdits(parts, at: version) else { return false }
    var input = ""
    var locks = [Int: Conversation.Word]()
    for part in parts {
      let mask = String(pinyin.dropFirst(part.id).prefix(part.spelling.count))
      if let word = edits[part.id] {
        locks[input.count] = word
        if KeypadIndex.code(word.spelling) == KeypadIndex.code(mask),
          NineKey.matches(word.spelling, mask: mask)
        {
          input += mask
        } else {
          input += mask.allSatisfy(\.isNumber) ? KeypadIndex.code(word.spelling) : word.spelling
        }
      } else {
        locks[input.count] = lockedWords[part.id]
        input += mask
      }
    }
    guard input.count <= Pinyin.maxInput else { return false }
    if !edits.isEmpty {
      compactBackup = nil
      if let fixedReading, edits.keys.contains(where: { $0 < fixedReading.count }) {
        self.fixedReading = nil
      }
      pinyin = input
      lockedWords = locks
      undoSpelling = nil
      refreshChoices()
      revision += 1
    }
    caret = input.count
    return true
  }

  private var habits: TypingHabits
  private var appliedWord: TypingHabits.WordPreference?

  private func corrections(from original: SentencePath?) -> [String: TypingHabits.WordPreference] {
    guard acceptsHabits, compactMode, let original else { return [:] }
    var result = [String: TypingHabits.WordPreference]()
    for path in compactPaths {
      result[path.text] = TypingHabits.WordPreference.correction(from: original, to: path)
    }
    return result
  }

  private func confirmedWord(for choice: Candidate) -> TypingHabits.WordPreference? {
    guard compactMode, let top = compactPaths.first,
      let path = compactPaths.first(where: { $0.text == choice.text })
    else { return nil }
    if let selected = compactEdits.lastWord, let index = path.parts.firstIndex(of: selected) {
      return .word(index, in: path)
    }
    return .correction(from: top, to: path)
  }

  private(set) var preferredNineKey: Candidate?
  var habitCount: Int { habits.count }
  var learnNineKeys: Bool {
    didSet {
      defaults.set(learnNineKeys, forKey: "learnNineKeys")
      if !learnNineKeys { habits.clear(defaults) }
      refreshChoices()
      revision += 1
    }
  }

  func clearHabits() {
    habits.clear(defaults)
    refreshChoices()
    revision += 1
  }

  func forgetCurrentCode(at version: Int) {
    guard revision == version, preferredNineKey != nil else { return }
    habits.forget(
      pinyin, compact: compactMode, path: compactPaths.first, word: appliedWord, defaults: defaults)
    refreshChoices()
    revision += 1
  }

  private var acceptsHabits: Bool {
    learnNineKeys && !disabled && !englishOnly && undoSpelling == nil && pinyin.count >= 2
      && pinyin.utf8.allSatisfy { (50...57).contains($0) }
  }

  private func canLearn(_ choice: Candidate) -> Bool {
    choice.consumed == pinyin.count && choice.text.allSatisfy(MixedInput.isHan)
      && hints[choice] != .personal && hints[choice]?.needsConfirmation != true
      && !personalizedTexts.contains(where: choice.text.contains)
  }

  private func applyHabits(paths: [SentencePath]) {
    guard acceptsHabits, chosenReading == nil, fixedReading == nil, compactLead == nil,
      compactEdits.isEmpty,
      lockedWords.isEmpty, choices.first.flatMap({ hints[$0] }) != .personal,
      let match = habits.preferred(pinyin, compact: compactMode, among: choices, paths: paths),
      canLearn(match)
    else { return }
    if let reading = spellings[match], let position = readings.firstIndex(of: reading) {
      readings.remove(at: position)
      readings.insert(reading, at: 0)
    }
    preferredNineKey = match
    if compactMode {
      guard let model = compactModel,
        let index = compactPaths.firstIndex(where: { $0.text == match.text }), index > 0
      else { return }
      appliedWord = .correction(from: compactPaths[0], to: compactPaths[index])
      let path = compactPaths.remove(at: index)
      compactPaths.insert(path, at: 0)
      // Other variants must agree with the personalized winner everywhere
      // except the requested span. No manual locks are active in this branch.
      compactPaths = Array(
        model.diversifyCompact(compactPaths, mask: pinyin, pinned: [:]).prefix(10))
      publishCompactPaths()
    } else {
      suggestions.choices.removeAll { $0 == match }
      suggestions.choices.insert(match, at: 0)
      sentence = paths.first(where: {
        $0.text == match.text && $0.consumed == pinyin.count && $0.parts.count > 1
      })
      wordSwitches = sentence.map { conversation.switches(for: $0, mask: pinyin) } ?? []
      bestReading =
        sentence?.parts.map(\.spelling).joined(separator: " ") ?? spellings[match] ?? match.text
    }
  }

  private var memory: CandidateMemory
  private var suggestions = PinyinSuggestions()
  var choices: [Candidate] { suggestions.choices }
  var hints: [Candidate: PinyinSuggestions.Hint] { suggestions.hints }
  var rememberedCount: Int { memory.count }
  private(set) var caret = 0
  var abbreviations: Bool {
    didSet {
      defaults.set(abbreviations, forKey: "abbreviations")
      revision += 1
      refreshChoices()
    }
  }
  var fuzzy: Bool {
    didSet {
      defaults.set(fuzzy, forKey: "fuzzy")
      refreshChoices()
    }
  }
  var rememberChoices: Bool {
    didSet {
      defaults.set(rememberChoices, forKey: "rememberChoices")
      revision += 1
      if !rememberChoices { memory.clear() }
      refreshChoices()
    }
  }
  func resetRanking() {
    revision += 1
    memory.clear()
    refreshChoices()
  }
  func cancelComposition() { compose("") }

  func moveInComposition(by amount: Int) {
    caret = max(0, min(pinyin.count, caret + max(-Pinyin.maxInput, min(Pinyin.maxInput, amount))))
  }
  var compositionLabel: String {
    guard caret < pinyin.count else { return pinyin }
    return String(pinyin.prefix(caret)) + "│" + pinyin.dropFirst(caret)
  }
  private(set) var restricted = false
  var paused: Bool {
    didSet {
      defaults.set(paused, forKey: "paused")
      if paused { lockedWords.removeAll() }
      recent = ""
      truncated = false
      decoder = SentenceDecoder()
      refreshChoices()
      revision += 1
    }
  }
  var disabled: Bool { paused || restricted }
  var insert: (String) -> Void = { _ in }
  var delete: () -> Void = {}
  var advance: (() -> Void)?
  var move: (Int) -> Void = { _ in }
  var matchesHost: (String) -> Bool = { _ in false }
  private(set) var shortcuts: [String]
  private(set) var truncated = false

  var completionPrefix: String? {
    guard !disabled, pinyin.isEmpty, translationInput(at: revision) != nil else { return nil }
    let prefix = String(recent.reversed().prefix { $0.isASCII && $0.isLetter }.reversed())
    guard (2...28).contains(prefix.count) else { return nil }
    return prefix
  }

  func complete(_ candidate: String, at version: Int) {
    guard revision == version, let prefix = completionPrefix,
      candidate.allSatisfy({ $0.isASCII && $0.isLetter }),
      candidate.count > prefix.count, candidate.lowercased().hasPrefix(prefix.lowercased())
    else { return }
    let tail = String(candidate.dropFirst(prefix.count))
    commit((prefix == prefix.uppercased() ? tail.uppercased() : tail) + " ")
  }

  func moveCursor(by offset: Int) {
    guard pinyin.isEmpty, offset != 0 else { return }
    clear()
    move(max(-20, min(20, offset)))
  }

  // Pinned phrases are opt-in. No automatic clipboard, frequency or keystroke log.
  func pin(_ text: String, at version: Int) {
    guard !truncated, text == translationInput(at: version), Self.isShortcut(text),
      !shortcuts.contains(text), shortcuts.count < 30
    else { return }
    shortcuts.insert(text, at: 0)
    defaults.set(shortcuts, forKey: "keyboardShortcuts")
  }

  func unpin(_ text: String) {
    shortcuts.removeAll { $0 == text }
    defaults.set(shortcuts, forKey: "keyboardShortcuts")
  }

  private static func isShortcut(_ text: String) -> Bool {
    (1...80).contains(text.count) && text.isSingleLineInput
  }

  func insertShortcut(_ text: String) {
    guard pinyin.isEmpty, text.isSingleLineInput else { return }
    commit(text)
  }

  func appendTranslation(_ text: String, for input: String, at version: Int) {
    guard !truncated, translationInput(at: version) == input, text.isSingleLineInput,
      matchesHost(recent)
    else { return }
    commit((recent.last?.isWhitespace == true ? "" : " ") + text)
    clear()
  }

  init(
    defaults: UserDefaults = .standard, conversation: Conversation = .shared,
    keypadIndex: KeypadIndex? = nil,
    shortcutsDictionary: Pinyin? = nil,
    dictionary: @escaping () -> Pinyin = { .bundled }
  ) {
    self.defaults = defaults
    self.conversation = conversation
    glideEnabled = defaults.object(forKey: "glideEnabled") as? Bool ?? true
    let enabled = defaults.bool(forKey: "rememberPairs")
    rememberPairs = enabled
    predictionMemory = PredictionMemory(defaults: enabled ? defaults : nil)
    repairEnabled = defaults.object(forKey: "repairEnabled") as? Bool ?? true
    predictionsEnabled = defaults.object(forKey: "predictionsEnabled") as? Bool ?? true
    personalSuggestions = defaults.bool(forKey: "personalSuggestions")
    self.keypadIndex = keypadIndex
    nineKeys = defaults.bool(forKey: "nineKeys")
    mixedInput = defaults.object(forKey: "mixedInput") as? Bool ?? true
    mixedSpacing = defaults.object(forKey: "mixedSpacing") as? Bool ?? true
    self.shortcutsDictionary = shortcutsDictionary
    habits = TypingHabits(defaults: defaults)
    learnNineKeys = defaults.bool(forKey: "learnNineKeys")
    memory = CandidateMemory(defaults: defaults)
    abbreviations = defaults.object(forKey: "abbreviations") as? Bool ?? true
    fuzzy = defaults.bool(forKey: "fuzzy")
    rememberChoices = defaults.bool(forKey: "rememberChoices")
    shortcuts = Array(
      (defaults.stringArray(forKey: "keyboardShortcuts") ?? []).filter(Self.isShortcut).prefix(30))
    self.dictionary = dictionary
    paused = defaults.bool(forKey: "paused")
  }

  /// Preview only a complete first candidate. Never commit a preview into the host.
  func suggestions(from language: Language) -> [Lesson] {
    guard !disabled, !sensitiveContext else { return [] }
    var text = recent
    if !pinyin.isEmpty {
      guard let first = choices.first, first.consumed == pinyin.count else { return [] }
      text += first.text
    }
    if language == .zh, let sentence = text.split(whereSeparator: { "。！？!?".contains($0) }).last,
      WeatherPlan.containsCondition(sentence)
    {
      return []
    }
    let fragments = text.split { "，。！？；,.!?;".contains($0) }
    guard let last = fragments.last(where: { !$0.allSatisfy(\.isWhitespace) }) else { return [] }
    return Lesson.find(String(last), from: language)
  }

  struct LetterChoice: Equatable {
    let digit: Int
    let revision: Int
    let position: Int
    let canReplace: Bool
    var letters: String { KeypadIndex.groups[digit] }
  }

  func letterChoice(for digit: Int) -> LetterChoice? {
    guard (2...9).contains(digit) else { return nil }
    let prior = pinyin.prefix(caret).last
    let replace = prior.map { KeypadIndex.code(String($0)) == String(digit) } ?? false
    return LetterChoice(digit: digit, revision: revision, position: caret, canReplace: replace)
  }

  func specifyLetter(_ letter: String, choice: LetterChoice, replacing: Bool) {
    guard letterChoice(for: choice.digit) == choice, letter.count == 1,
      choice.letters.contains(letter)
    else { return }
    if !replacing {
      type(letter, composing: true)
      return
    }
    guard choice.canReplace else { return }
    let start = caret - 1
    compose(
      String(pinyin.prefix(start)) + letter + pinyin.dropFirst(caret), caret: caret,
      edit: start..<caret)
  }

  private var punctuationChoice: Candidate? {
    guard !pinyin.isEmpty, let first = choices.first, first.consumed == pinyin.count,
      hints[first]?.needsConfirmation != true
    else { return nil }
    return first
  }

  var canCommitCompactQuestion: Bool {
    compactMode && containsDigits && punctuationChoice != nil
  }

  private func questionReview(_ mark: String, choice: Candidate?) -> CommitReview? {
    guard mark == "？" || mark == "?", !disabled, !truncated, !sensitiveContext else { return nil }
    if let choice {
      return reviewForSelection(choice, explicit: false)?.appendingQuestionMark(mark)
    }
    guard pinyin.isEmpty, let review, review.revision == revision, matchesReview(review) else {
      return nil
    }
    return review.appendingQuestionMark(mark)
  }

  func type(_ character: String, composing: Bool) {
    if composing {
      guard pinyin.count < Pinyin.maxInput else { return }
      guard
        character.utf8.allSatisfy({
          (97...122).contains($0) || (65...90).contains($0) || (50...57).contains($0)
        }),
        pinyin.count + character.count <= Pinyin.maxInput
      else { return }
      compose(
        String(pinyin.prefix(caret)) + character + pinyin.dropFirst(caret),
        caret: caret + character.count, edit: caret..<caret)
    } else {
      if compactMode && choices.isEmpty { return }
      // A punctuation key commits the whole composition, never just the first prefix.
      let choice = punctuationChoice
      let prefix = choice?.text ?? pinyin
      // An incomplete digit string is a composition, never a literal phone number.
      if containsDigits && prefix == pinyin { return }
      let receipt = questionReview(character, choice: choice)
      compose("")
      commit(
        prefix + character,
        separating: !prefix.isEmpty
          || character.count == 1 && character.allSatisfy(MixedInput.latin))
      publishReview(receipt)
    }
  }

  private func reviewForSelection(_ choice: Candidate, explicit: Bool) -> CommitReview? {
    guard !disabled, !truncated, !sensitiveContext, choice.consumed == pinyin.count,
      CommitReview.eligible(choice.text),
      !personalizedTexts.contains(where: choice.text.contains), let length = endContextLength(),
      length >= recent.utf16.count, recent.isEmpty || matchesHost(recent)
    else { return nil }
    let separator =
      mixedInput && mixedSpacing && MixedInput.separated(recent.last, choice.text.first)
    let inserted = (separator ? " " : "") + choice.text
    guard recent.count + inserted.count <= 80 else { return nil }
    let other = Array(
      choices.lazy.filter { item in
        item != choice && item.consumed == choice.consumed && CommitReview.eligible(item.text)
          && self.hints[item]?.needsConfirmation != true && self.hints[item] != .personal
          && !self.personalizedTexts.contains(where: item.text.contains)
      }.prefix(12)
    ).sorted {
      CommitReview.distance(from: choice.text, to: $0.text)
        < CommitReview.distance(from: choice.text, to: $1.text)
    }
    let readings = Dictionary(
      uniqueKeysWithValues: other.map { ($0, spellings[$0] ?? pinyin.lowercased()) })
    return CommitReview(
      revision: revision, hostLength: length, previous: recent, inserted: inserted, raw: pinyin,
      caret: caret,
      compact: compactMode, alternatives: other, spellings: readings,
      wordPreferences: corrections(from: compactPaths.first { $0.text == choice.text }),
      previousHabits: explicit && acceptsHabits ? habits : nil,
      previousMemory: explicit && rememberChoices && !compactMode ? memory : nil)
  }

  private func matchesReview(_ receipt: CommitReview) -> Bool {
    !disabled && !truncated && !sensitiveContext && receipt.expected == recent
      && ContinuousClock.now < receipt.expires
      && endContextLength() == receipt.expectedLength
      && matchesHost(recent)
  }

  private func publishReview(_ receipt: CommitReview?) {
    if var receipt, matchesReview(receipt) {
      receipt.revision = revision
      review = receipt
    }
  }

  func expireReview(at version: Int) {
    if review?.revision == version { review = nil }
  }

  @discardableResult
  func revise(_ candidate: Candidate?, at version: Int) -> SuffixEdit.Result {
    guard let receipt = review, revision == version, version == receipt.revision,
      ContinuousClock.now < receipt.expires,
      !disabled, !sensitiveContext, !truncated, pinyin.isEmpty, recent == receipt.expected,
      !applyingReview,
      let edit = receipt.edit(replacingWith: candidate)
    else { return .stale }
    applyingReview = true
    defer { applyingReview = false }
    let result = edit.apply(
      matches: { expected in
        let expectedLength =
          receipt.hostLength - receipt.previous.utf16.count + expected.utf16.count
        return self.revision == version && self.endContextLength() == expectedLength
          && (expected.isEmpty || self.matchesHost(expected))
      }, delete: delete, insert: insert)
    guard result == .applied else {
      clear()
      return result
    }
    if let prior = receipt.previousHabits, learnNineKeys {
      habits = prior
      habits.save(defaults)
    }
    if let prior = receipt.previousMemory, rememberChoices {
      memory = prior
      memory.persist()
    }
    recent = edit.keep + edit.append
    revision += 1
    if case .continuation(let previous) = receipt.origin {
      // Continuations train only phrase ranking. Never treat their short
      // prefix as the complete spelling of the replacement.
      if rememberPairs, let previous {
        predictionMemory = previous
        if let candidate {
          recordPrediction(candidate.text, after: receipt.previous)
        } else {
          predictionMemory.save(defaults)
        }
      }
      if candidate == nil && !receipt.raw.isEmpty { compose(receipt.raw, caret: receipt.caret) }
      return .applied
    }
    if let candidate {
      if learnNineKeys && receipt.raw.utf8.allSatisfy({ (50...57).contains($0) })
        && receipt.raw.count >= 2
      {
        habits.record(
          receipt.raw, compact: receipt.compact, choice: candidate.text, filteredPath: nil,
          word: receipt.wordPreferences[candidate.text],
          defaults: defaults)
      }
      if rememberChoices, !receipt.compact, let spelling = receipt.spellings[candidate] {
        memory.record(candidate, input: spelling, dictionary: dictionary())
      }
    } else {
      compactMode = receipt.compact && abbreviations
      compose(receipt.raw, caret: receipt.caret)
    }
    return .applied
  }

  func select(_ choice: Candidate, explicit: Bool = true) {
    guard choices.contains(choice) else { return }
    let receipt = reviewForSelection(choice, explicit: explicit)
    if explicit, compactBackup == nil, acceptsHabits, canLearn(choice) {
      let filteredPath = compactLead == nil ? nil : compactPaths.first { $0.text == choice.text }
      habits.record(
        pinyin, compact: compactMode, choice: choice.text, filteredPath: filteredPath,
        word: confirmedWord(for: choice),
        defaults: defaults)
    }
    if explicit, !compactMode, rememberChoices, !disabled, hints[choice] != .personal,
      hints[choice]?.needsConfirmation != true,
      choice.text.first.map(MixedInput.isHan) == true
    {
      let key = spellings[choice] ?? pinyin.lowercased()
      if choice.consumed == pinyin.count {
        memory.record(choice, input: key, dictionary: dictionary())
      }
    }
    compose(String(pinyin.dropFirst(choice.consumed)), edit: 0..<choice.consumed)
    commit(choice.text, separating: true)
    publishReview(receipt)
    if !pinyin.isEmpty { refreshChoices() }
  }

  func typeInlineLetter(_ letter: String) {
    guard pinyin.isEmpty, letter.count == 1, letter.allSatisfy(MixedInput.latin) else { return }
    commit(letter, separating: true)
  }

  func space() {
    if let first = choices.first {
      select(first, explicit: false)
    } else if pinyin.isEmpty {
      commit(" ")
    } else if !containsDigits && !compactMode {
      confirmLiteral()
    }
  }

  /// Switch direction only after an explicit selection. A language toggle must not send a draft.
  var canSwitchDirection: Bool { pinyin.isEmpty }

  func confirmLiteral() {
    let raw = pinyin
    compose("")
    commit(raw.isEmpty ? "\n" : raw, separating: !raw.isEmpty)
  }

  func backspace() {
    if !pinyin.isEmpty {
      guard caret > 0 else { return }
      compose(
        String(pinyin.prefix(caret - 1)) + pinyin.dropFirst(caret), caret: caret - 1,
        edit: (caret - 1)..<caret)
      return
    }
    if !recent.isEmpty { recent.removeLast() }
    revision += 1
    delete()
  }

  func clear(restricted: Bool? = nil) {
    if let restricted { self.restricted = restricted }
    recent = ""
    truncated = false
    compose("")
    revision += 1
  }

  private var sensitiveContext: Bool {
    LearningRequest.containsSensitiveTerm(recent)
  }

  /// Time words can be processed on device without changing remote request eligibility.
  func localRequest(at version: Int, from source: Language, to target: Language) -> LearningRequest?
  {
    guard version == revision, !disabled, pinyin.isEmpty else { return nil }
    guard !sensitiveContext, !truncated else { return nil }
    return LearningRequest(recent, from: source, to: target).activeLocalSentence()
  }

  /// Invalidate a delayed result even when the user deletes and retypes identical text.
  func translationInput(at version: Int) -> String? {
    guard version == revision, !disabled, pinyin.isEmpty else { return nil }
    let input = recent.trimmingCharacters(in: .whitespacesAndNewlines)
    guard input.count > 1, !input.contains(where: { $0.isNumber }),
      !input.contains("@"), !input.contains("://")
    else { return nil }
    return input
  }

  private func compose(_ newValue: String, caret: Int? = nil, edit: Range<Int>? = nil) {
    guard pinyin != newValue else { return }
    compactBackup = nil
    if let chosenReading, let edit, edit.isEmpty, edit.lowerBound >= chosenReading.count,
      lockedWords.isEmpty
    {
      fixedReading = chosenReading
    }
    if let fixedReading, (edit?.lowerBound ?? 0) < fixedReading.count { self.fixedReading = nil }
    if !compactEdits.isEmpty { compactEdits.edit(edit, delta: newValue.count - pinyin.count) }
    if let lead = compactLead, (edit?.lowerBound ?? 0) < lead.spelling.count {
      compactLead = nil
    }
    undoSpelling = nil
    chosenReading = nil
    englishOnly = false
    if !lockedWords.isEmpty {
      var retained = [Int: Conversation.Word]()
      if let edit {
        for (position, word) in lockedWords {
          if position + word.spelling.count <= edit.lowerBound {
            retained[position] = word
          } else if position >= edit.upperBound {
            retained[position + newValue.count - pinyin.count] = word
          }
        }
      }
      lockedWords = retained
    }
    pinyin = newValue
    self.caret = caret ?? newValue.count
    refreshChoices()
    revision += 1
  }

  private func offerExtendedTerms(_ mask: String, lexicon: Pinyin) {
    guard !englishOnly, lockedWords.isEmpty, mask.count <= 24,
      !pinyin.contains(where: \.isUppercase)
    else { return }
    let entries = conversation.extended.matches(mask, limit: ExtendedLexicon.candidateLimit)
    guard !entries.isEmpty else { return }
    if let chosenReading, !readings.contains(chosenReading) {
      suggestions = PinyinSuggestions()
      bestReading = chosenReading
    }
    var known = Set(choices.map(\.text))
    let exact =
      containsDigits
      ? !readings.isEmpty && readings.contains(where: { $0.count == mask.count })
      : lexicon.rowID(mask) != nil
    let first = choices.first
    let protect = exact || first.flatMap { hints[$0] } != nil || sentence != nil
    var slot = protect ? min(choices.count, 3) : min(1, choices.count)
    var inserted = false
    for word in entries {
      if containsDigits && !readings.contains(word.spelling) { readings.append(word.spelling) }
      guard chosenReading == nil || chosenReading == word.spelling, known.insert(word.text).inserted
      else { continue }
      let choice = Candidate(text: word.text, consumed: mask.count)
      if !inserted && !protect
        && (word.text.count >= 3 || first?.consumed != mask.count || chosenReading != nil)
      {
        slot = 0
      }
      inserted = true
      suggestions.choices.insert(choice, at: slot)
      spellings[choice] = word.spelling
      if slot == 0 && containsDigits {
        bestReading = word.spelling
        readings.removeAll { $0 == word.spelling }
        readings.insert(word.spelling, at: 0)
      }
      slot += 1
    }
  }

  private func refreshChoices() {
    preferredNineKey = nil
    appliedWord = nil
    sentence = nil
    wordSwitches = []
    readings = []
    bestReading = ""
    spellings = [:]
    if pinyin.isEmpty { preferOrdinary = false }
    if !abbreviations || disabled || pinyin.isEmpty || pinyin.contains(where: \.isUppercase) {
      compactMode = false
      compactBackup = nil
    }
    compactPaths = []
    if !compactMode {
      if !compactEdits.isEmpty { compactEdits = CompactEdits() }
      if !compactLeads.isEmpty { compactLeads = [] }
      compactLead = nil
      if pinyin.isEmpty { compactDecoder = SentenceDecoder(compact: true) }
    } else {
      compactPaths = decodeCompact(context: predictionsEnabled ? recent : "")
      publishCompactPaths()
      applyHabits(paths: compactPaths)
      return
    }
    guard !pinyin.isEmpty else {
      suggestions = PinyinSuggestions()
      decoder = SentenceDecoder()
      return
    }
    let lexicon = dictionary()
    let shortcuts = abbreviations ? (shortcutsDictionary ?? .shortcuts) : nil
    func preferred(_ reading: String) -> String? {
      rememberChoices && !disabled ? memory.preferred(for: reading, in: lexicon) : nil
    }
    let lower = lookupMask
    let context = !disabled && predictionsEnabled ? recent : ""
    let paths = decoder.paths(
      input: lower, context: context, model: activeModel, dictionary: lexicon,
      index: keypadIndex ?? .shared, pinned: lockedWords)
    defer {
      offerExtendedTerms(lower, lexicon: lexicon)
      offerPersonalTerms(lower)
      offerLetterSentence(context: context)
      applyHabits(paths: paths)
    }
    let long = pinyin.count > 48
    let lookup = long ? String(lower.prefix(24)) : lower
    let decoded = paths.first.flatMap { path -> String? in
      guard !long, lower.count >= 9, path.consumed == lower.count, path.parts.count > 1,
        !pinyin.contains(where: \.isUppercase), !englishOnly, chosenReading == nil
      else { return nil }
      return path.text
    }
    var keypad: NineKey?
    if containsDigits {
      let engine = NineKey(index: keypadIndex ?? .shared, dictionary: lexicon, shortcuts: shortcuts)
      keypad = engine
      let result = engine.resolve(
        lookup, filter: chosenReading, preferred: preferred, decoded: decoded)
      suggestions = result.suggestions
      readings = result.readings
      if let fixedReading {
        readings.removeAll { $0 == fixedReading }
        readings.insert(fixedReading, at: 0)
      }
      bestReading = result.bestReading
      spellings = result.spellings
    } else {
      suggestions = PinyinSuggestions(
        input: lookup, dictionary: lexicon, shortcuts: shortcuts, fuzzy: fuzzy,
        preferred: preferred(lookup), decoded: decoded)
    }
    guard chosenReading == nil else { return }
    if mixedInput && !long && fixedReading == nil {
      suggestions.mergeLatin(
        input: pinyin, keypad: keypad, dictionary: lexicon, spaced: mixedSpacing,
        index: keypadIndex ?? .shared)
    }
    if englishOnly {
      suggestions.choices = choices.filter { hints[$0] == .english }
    }
    if keypad != nil, let first = choices.first, let hint = hints[first],
      hint == .mixed || hint == .english
    {
      bestReading = first.text
    }
    guard !englishOnly, let path = paths.first, !pinyin.contains(where: \.isUppercase) else {
      return
    }
    if let firstLock = lockedWords.keys.min() {
      suggestions.choices.removeAll { $0.consumed > firstLock }
    }
    let first = choices.first
    if path.consumed < lower.count {
      if first?.consumed != lower.count && path.parts.count > 1 {
        let partial = Candidate(text: path.text, consumed: path.consumed)
        suggestions.choices.removeAll { $0.text == partial.text }
        suggestions.choices.insert(partial, at: 0)
        if containsDigits { bestReading = path.parts.map(\.spelling).joined(separator: " ") + " …" }
      }
      return
    }
    let hint = first.flatMap { hints[$0] }
    let explicitMatch =
      hint == .preferred || hint == .shortcut || hint == .english
      || hint?.needsConfirmation == true && first?.consumed == lower.count
    let wholeKey =
      containsDigits
      ? !(keypadIndex ?? .shared).words("p" + KeypadIndex.code(lower)).isEmpty
      : lexicon.rowID(lower) != nil
    // A complete chain of known Chinese words can cross an accidental Latin
    // abbreviation boundary (e.g. "wan ban" contains "nba").
    let knownChain =
      (path.parts.count >= 3 || path.parts.first?.text == "我们")
      && path.parts.allSatisfy { activeModel.classes[$0.text] != nil }
    if !long && lockedWords.isEmpty
      && (explicitMatch || (wholeKey && context.isEmpty)
        || (hint == .mixed && (containsDigits || (path.parts.count < 4 && !knownChain))))
    {
      return
    }
    if path.parts.count == 1 && lockedWords.isEmpty {
      let last = conversation.previousWord(context)
      // A specific continuation such as 你 → 好 outranks a general verb class.
      if let first, first.consumed == lower.count,
        conversation.next(context, personal: [], memory: ranking).first == first.text
      {
        return
      }
      // A confirmed 给 + recipient can precede a standalone contact verb.
      // Some full readings exist in Context.tsv but not in Pinyin.tsv.
      let contact =
        conversation.classes[last] == "who" && context.hasSuffix("给" + last)
        && conversation.classes[path.text] == "send" && FollowUp.expressions[path.text] != nil
      guard !last.isEmpty, path.text != first?.text, wholeKey || contact,
        let word = conversation.readings[lower]?.first(where: { $0.text == path.text })
          ?? conversation.digits[lower]?.first(where: { $0.text == path.text }),
        conversation.transition(from: last, tag: conversation.classes[last] ?? "", to: word) > 0
      else { return }
    }
    if lockedWords.isEmpty && path.parts.count > 1 && lower.count < 7 { return }
    let choice = Candidate(text: path.text, consumed: path.consumed)
    suggestions.choices.removeAll { $0.text == choice.text }
    suggestions.choices.insert(choice, at: 0)
    if path.parts.count == 1, let part = path.parts.first, containsDigits {
      bestReading = part.spelling
      spellings[choice] = part.spelling
    }
    if path.parts.count > 1 {
      sentence = path
      wordSwitches = conversation.switches(for: path, mask: lower)
      suggestions.hints[choice] = .sentence
      bestReading = path.parts.map(\.spelling).joined(separator: " ")
      for other in paths.dropFirst().reversed() where other.parts.count > 1 {
        let option = Candidate(text: other.text, consumed: other.consumed)
        if !suggestions.choices.contains(option) {
          suggestions.choices.insert(option, at: 1)
          suggestions.hints[option] = .sentence
        }
      }
    }
  }

  private func commit(_ value: String, separating: Bool = false) {
    let space =
      separating && mixedInput && mixedSpacing && !disabled
      && MixedInput.separated(recent.last, value.first)
    let text = (space ? " " : "") + value
    if !disabled {
      let combined = recent + text
      truncated = !text.contains("\n") && (truncated || combined.count > 80)
      recent = text.contains("\n") ? "" : String(combined.suffix(80))
    }
    revision += 1
    insert(text)
  }
}
