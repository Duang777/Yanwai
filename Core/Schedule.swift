import Foundation

/// Recognize a bounded set of complete schedules, not arbitrary text containing numbers.
enum Schedule {
  private struct Day {
    let zh, en, ja, ko: String
  }
  private static let days = [
    Day(zh: "今天", en: "today", ja: "今日", ko: "오늘"),
    Day(zh: "明天", en: "tomorrow", ja: "明日", ko: "내일"),
    Day(zh: "后天", en: "the day after tomorrow", ja: "明後日", ko: "모레"),
  ]
  private static let hours = ["一", "两", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二"]
  private static let english = [
    "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
    "twelve",
  ]

  static func match(_ request: LearningRequest) -> (sentence: String, focus: String)? {
    guard request.source == .zh, request.target != .zh, request.text.count <= 24 else { return nil }
    var rest = request.text.trimmingCharacters(in: CharacterSet(charactersIn: "。！.!"))[...]
    func eat(_ prefix: String) -> Bool {
      guard rest.hasPrefix(prefix) else { return false }
      rest = rest.dropFirst(prefix.count)
      return true
    }
    let plural = eat("我们")
    guard let day = days.first(where: { eat($0.zh) }) else { return nil }
    let period = ["早上", "上午", "下午", "晚上"].first(where: eat)
    guard let hour = hours.firstIndex(where: { eat($0 + "点") }) else { return nil }
    let half = eat("半")
    let event = String(rest)
    let meeting = ["开会", "在公司开会", "在会议室开会"].contains(event)
    guard meeting || event == "见" || event == "起床" && plural || event.isEmpty && !plural else {
      return nil
    }

    let morning = period == "早上" || period == "上午"
    let afternoon = period == "下午"
    if period != nil {
      guard
        morning && (4...11).contains(hour + 1) || afternoon && (1...6).contains(hour + 1)
          || period == "晚上" && (6...11).contains(hour + 1)
      else { return nil }
    }
    let place = event == "在公司开会" ? "office" : event == "在会议室开会" ? "room" : ""
    switch request.target {
    case .en:
      let clock = english[hour] + (half ? " thirty" : "")
      let part = period == nil ? "" : morning ? " morning" : afternoon ? " afternoon" : " evening"
      let date =
        day.zh == "今天" && period != nil
        ? (period == "晚上" ? "tonight" : "this" + part)
        : day.zh == "后天" && period != nil ? "in the" + part + " " + day.en : day.en + part
      let at = "at " + clock
      let lead =
        meeting
        ? "We have a meeting"
          + (place == "office"
            ? " at the office" : place == "room" ? " in the conference room" : "") + " "
        : event == "见" ? "See you " : event == "起床" ? "We’re getting up " : ""
      if event.isEmpty { return (clock + " " + date, clock) }
      return (lead + at + " " + date + ".", at)
    case .ja:
      let clock = String(hour + 1) + "時" + (half ? "半" : "")
      let time = day.ja + (period == nil ? "" : morning ? "の午前" : "の午後") + clock
      let location = place == "room" ? "会議室で" : place == "office" ? "会社で" : ""
      let tail =
        meeting
        ? "に" + location + "会議があります。" : event == "见" ? "に会いましょう。" : event == "起床" ? "に起きます。" : ""
      return (time + tail, clock)
    case .ko:
      let clock = String(hour + 1) + "시" + (half ? " 반" : "")
      let time = day.ko + (period == nil ? " " : morning ? " 오전 " : " 오후 ") + clock
      let location = place == "room" ? "회의실에서 " : place == "office" ? "회사에서 " : ""
      let tail =
        meeting
        ? "에 " + location + "회의가 있어요." : event == "见" ? "에 만나요." : event == "起床" ? "에 일어나요." : ""
      return (time + tail, clock)
    case .zh: return nil
    }
  }
}
