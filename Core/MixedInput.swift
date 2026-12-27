import Foundation

/// Candidate generation is entirely local. Only a chosen candidate is committed.
enum MixedInput {
  static let vocabulary = """
    iPhone iPad iOS Mac MacBook AirPods Apple Watch Pro Max Android Windows Linux GitHub ChatGPT OpenAI
    SwiftUI Swift Python JavaScript Java TypeScript React Xcode Figma Excel Word PowerPoint Keynote Notion
    WeChat Zoom Slack Teams Outlook Google Chrome Safari Gmail FaceTime Instagram YouTube TikTok Netflix
    PDF PPT ZIP JPG PNG GIF USB WiFi Bluetooth VPN CEO App AI API UI UX URL ID VIP OK DNA MBA
    ASAP BTW FYI KPI SDK SQL HTML CSS JSON HTTP HTTPS QR PC CPU GPU SSD IT HR GPS TV NBA MVP
    hello hi thanks thank you sorry bye yes no good morning night afternoon happy birthday weekend work
    meeting email mail call coffee tea dinner lunch breakfast office tomorrow today tonight home taxi
    hotel airport hospital museum library restaurant time online offline link file photo video test
    code bug review design plan deadline update demo project report feedback schedule check share
    send address message please help team sync copy done ready welcome cool party shopping
    English music game ticket train flight book order class school friend love like
    """.split(whereSeparator: \.isWhitespace).map(String.init).filter {
      $0.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) }
    }
  // QWERTY-only literal matches. No substring replacement inside pinyin,
  // and no expansion of the much more ambiguous numeric vocabulary.
  static let letterTerms = Dictionary(
    uniqueKeysWithValues: [
      "thank you", "thank you so much", "good morning", "good afternoon", "good night",
      "how are you", "see you", "see you tomorrow", "on my way", "happy birthday",
      "have a nice day", "no problem", "I love you", "I am sorry", "let me know",
      "camera", "laptop", "release", "system", "timeline", "January", "download",
      "Kotlin", "AirTag", "Microsoft", "London",
    ].map { ($0.lowercased().replacingOccurrences(of: " ", with: ""), $0) })

  private static let exact = Dictionary(
    vocabulary.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
  private static let numbers = Dictionary(grouping: vocabulary) { KeypadIndex.code($0) }

  static func isCommon(_ word: String) -> Bool { exact[word.lowercased()] != nil }
  static func isHan(_ c: Character) -> Bool {
    c.unicodeScalars.first.map { (0x3400...0x9fff).contains($0.value) } ?? false
  }

  static func latin(_ c: Character) -> Bool { c.isASCII && c.isLetter }

  static func separated(_ left: Character?, _ right: Character?) -> Bool {
    guard let left, let right else { return false }
    return isHan(left) && latin(right) || latin(left) && isHan(right)
  }

  static func candidates(
    input: String, keypad: NineKey?, dictionary: Pinyin, spaced: Bool, index: KeypadIndex
  )
    -> [Candidate]
  {
    let mask = input.lowercased()
    let numeric = keypad != nil
    let code = numeric ? KeypadIndex.code(mask) : mask
    let count = code.utf8.count
    guard (1...Pinyin.maxInput).contains(count) else { return [] }
    var result = [Candidate]()
    func add(_ value: String) {
      guard !result.contains(where: { $0.text == value }) else { return }
      result.append(Candidate(text: value, consumed: count))
    }
    func terms(_ part: String, mask: String) -> [String] {
      if numeric {
        return (numbers[part] ?? []).filter { NineKey.matches($0.lowercased(), mask: mask) }
      }
      return exact[part].map { [$0] } ?? []
    }
    func chinese(_ part: String) -> String? {
      if part.isEmpty { return "" }
      if let keypad {
        let digits = KeypadIndex.code(part)
        if let reading = keypad.index.words("p" + digits).first(where: {
          NineKey.matches($0, mask: part)
        }) {
          return dictionary.direct(reading, limit: 1).first
        }
        return nil
      }
      if let word = dictionary.direct(part, limit: 1).first { return word }
      let candidate = dictionary.candidates(part).first
      return candidate?.consumed == part.count ? candidate?.text : nil
    }

    if !numeric && input != mask { add(input) }
    if !numeric, let word = letterTerms[mask] { add(word) }
    for word in terms(code, mask: mask) { add(word) }

    // Recognize one embedded English term, preferring the longest complete match.
    let fullChinese = numeric ? !index.words("p" + code).isEmpty : dictionary.rowID(mask) != nil
    if count >= 4 && !fullChinese && terms(code, mask: mask).isEmpty {
      let chars = Array(code.utf8)
      let letters = Array(mask.utf8)
      let raw = Array(input.utf8)
      outer: for width in (2...min(count - 1, 12)).reversed() {
        for start in 0...(count - width) {
          let end = start + width
          guard start != 1, count - end != 1 else { continue }
          let token = String(decoding: chars[start..<end], as: UTF8.self)
          let piece = String(decoding: letters[start..<end], as: UTF8.self)
          let term = terms(token, mask: piece).first
          let arbitrary =
            !numeric && width >= 5 && term == nil
            && (dictionary.rowID(String(decoding: letters[..<start], as: UTF8.self)) != nil
              || dictionary.rowID(String(decoding: letters[end...], as: UTF8.self)) != nil)
            && index.words("e" + KeypadIndex.code(piece)).contains(piece)
          guard let word = term ?? (arbitrary ? piece : nil),
            // Short everyday words such as "he" are too ambiguous inside pinyin.
            word.count >= 4 || word == word.uppercased() || word == "App" || word == "iOS"
              || word == "Mac",
            let left = chinese(String(decoding: letters[..<start], as: UTF8.self)),
            let right = chinese(String(decoding: letters[end...], as: UTF8.self))
          else { continue }
          if numeric {
            let before = [
              "我用", "我们用", "你用", "我想用", "我要用", "我在", "我", "你", "他", "我们", "用", "发个", "发我", "发给我",
              "发", "传个", "给我", "打开", "更新", "下载", "安装", "回复", "查看", "请", "请用", "试试", "今天", "明天",
              "开个", "这个", "那个", "可以用", "看一下", "我喜欢", "我想买", "我有", "我需要",
            ]
            let after = [
              "给我", "给你", "发给我", "发给你", "发我", "文件", "开会", "在哪", "是什么", "链接", "下载", "怎么用", "可以吗",
              "会议", "一下", "手机", "文档", "版", "有问题", "怎么样",
            ]
            guard
              (left.isEmpty || before.contains(left)) && (right.isEmpty || after.contains(right))
            else { continue }
          }
          let original = String(decoding: raw[start..<end], as: UTF8.self)
          let chosen = !numeric && original != piece ? original : word
          let option = [left, chosen, right].filter { !$0.isEmpty }.joined(
            separator: spaced ? " " : "")
          if !numeric && original != piece && !left.isEmpty {
            result.insert(Candidate(text: option, consumed: count), at: 0)
          } else {
            add(option)
          }
          if result.count >= 3 { break outer }
        }
      }
    }
    if let keypad {
      for word in keypad.index.words("e" + code) where NineKey.matches(word, mask: mask) {
        if exact[word] == nil { add(word) }
      }
    } else if count >= 3 && result.isEmpty {
      if index.words("e" + KeypadIndex.code(mask)).contains(mask) { add(input) }
      for word in vocabulary where word.lowercased().hasPrefix(mask) {
        add(word)
        if result.count == 2 { break }
      }
    }
    if numeric, count == 1, let digit = Int(code), (2...9).contains(digit) {
      for letter in KeypadIndex.groups[digit] { add(String(letter)) }
    }
    return result
  }
}

extension PinyinSuggestions {
  mutating func mergeLatin(
    input: String, keypad: NineKey?, dictionary: Pinyin, spaced: Bool, index: KeypadIndex = .shared
  ) {
    let alternatives = MixedInput.candidates(
      input: input, keypad: keypad, dictionary: dictionary, spaced: spaced,
      index: keypad?.index ?? index)
    let numeric = keypad != nil
    let exact =
      numeric
      ? keypad?.index.words("p" + KeypadIndex.code(input)).isEmpty == false
      : dictionary.rowID(input.lowercased()) != nil
    let hasFull = choices.first?.consumed == input.count
    var next = hasFull ? 1 : 0
    for (i, alternative) in alternatives.enumerated() {
      let text = alternative.text
      let mixed = text.contains(where: MixedInput.isHan)
      let literal = !numeric && MixedInput.letterTerms[input.lowercased()] == text
      let completion = !numeric && !mixed && !literal && text.count > input.count
      let known = literal || MixedInput.isCommon(text)
      let capitalized = input != input.lowercased() && text == input
      let primary = i == 0 && !completion && ((!exact && (mixed || known)) || capitalized)
      let secondary = completion || numeric && !known && !mixed
      // A speculative multi-syllable Chinese path can be meaningless for an English code.
      // Keep the explicit prefix options and move that path behind them.
      if primary, numeric, !exact, let old = choices.first,
        old.consumed == input.count, hints[old] == nil, choices.count > 1
      {
        choices.removeFirst()
        choices.insert(old, at: min(6, choices.count))
      }
      let position = primary ? 0 : secondary ? max(next, 6) : next
      let slot = min(choices.count, position)
      choices.insert(alternative, at: slot)
      hints[alternative] = completion ? .completion : mixed ? .mixed : .english
      next = slot + 1
    }
  }
}

extension String {
  var isSingleLineInput: Bool {
    !isEmpty && count <= 650 && self == trimmingCharacters(in: .whitespacesAndNewlines)
      && !unicodeScalars.contains { CharacterSet.controlCharacters.union(.newlines).contains($0) }
  }
}
