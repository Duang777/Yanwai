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

  static let weekdays = [
    "周一": "Monday", "周二": "Tuesday", "周三": "Wednesday", "周四": "Thursday", "周五": "Friday",
    "周六": "Saturday", "周日": "Sunday",
  ]

  static func englishTime(day: String, period: String?) -> String {
    guard let date = weekdays[day] ?? days.first(where: { $0.zh == day })?.en else { return "" }
    guard let period else { return weekdays[day] != nil ? "on " + date : date }
    let part = period == "下午" ? "afternoon" : period == "晚上" ? "evening" : "morning"
    switch day {
    case "今天": return period == "晚上" ? "tonight" : "this " + part
    case "后天": return "in the " + part + " " + date
    default: return (weekdays[day] != nil ? "on " : "") + date + " " + part
    }
  }

  static func appointmentLesson(_ request: LearningRequest) -> EnglishPattern? {
    guard request.target == .en, ["你", "您", "我们"].contains(where: request.text.hasPrefix),
      let result = parse(request), result.focus.hasPrefix("at ")
    else { return nil }
    let clock = result.clock
    return EnglishPattern(
      sentence: result.sentence, focus: result.focus,
      meaning: "在" + clock, tip: "具体钟点前用 at，想问几点则用 What time。")
  }

  static func match(_ request: LearningRequest) -> (sentence: String, focus: String)? {
    guard let result = parse(request) else { return nil }
    return (result.sentence, result.focus)
  }

  private static func parse(_ request: LearningRequest) -> (
    sentence: String, focus: String, clock: String
  )? {
    guard request.source == .zh, request.target != .zh, request.text.count <= 24 else { return nil }
    var rest = request.text.trimmingCharacters(in: CharacterSet(charactersIn: "。！.!"))[...]
    func eat(_ prefix: String) -> Bool {
      guard rest.hasPrefix(prefix) else { return false }
      rest = rest.dropFirst(prefix.count)
      return true
    }
    let secondPerson = request.target == .en && (eat("你们") || eat("您") || eat("你"))
    let plural = !secondPerson && eat("我们")
    let question =
      request.target == .en && (secondPerson || plural) && (rest.last == "？" || rest.last == "?")
    if question { rest = rest.dropLast() }
    let day = days.first(where: { eat($0.zh) })
    let weekday = request.target == .en && day == nil ? weekdays.keys.first(where: eat) : nil
    let period = ["早上", "上午", "下午", "晚上"].first(where: eat)
    guard day != nil || weekday != nil || (secondPerson && period != nil) else { return nil }
    guard let hour = hours.firstIndex(where: { eat($0 + "点") }) else { return nil }
    let half = eat("半")
    let originalClock = hours[hour] + (half ? "点半" : "点")
    let particle = request.target == .en && (secondPerson || plural) && rest.last == "吗"
    if particle { rest = rest.dropLast() }
    let asking = particle || question
    let event = String(rest)
    let meeting = ["开会", "在公司开会", "在会议室开会"].contains(event)
    let rendezvous =
      plural && request.target == .en
      && ["见面", "在公司见面", "在会议室见面", "在地铁站见面"].contains(event)
    if !secondPerson {
      if asking && !rendezvous { return nil }
      guard
        meeting || rendezvous || event == "见" || event == "起床" && plural || event.isEmpty && !plural
      else {
        return nil
      }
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
      let date = englishTime(day: day?.zh ?? weekday ?? "今天", period: period)
      let at = "at " + clock
      if secondPerson {
        let lead: String
        switch event {
        case "见面": lead = asking ? "Are you meeting" : "You’re meeting"
        case "回来": lead = asking ? "Will you be back" : "You’ll be back"
        case "回家", "到家": lead = asking ? "Will you be home" : "You’ll be home"
        case "起床": lead = asking ? "Are you getting up" : "You’re getting up"
        case "下班": lead = asking ? "Do you get off work" : "You get off work"
        case "上班": lead = asking ? "Do you start work" : "You start work"
        case "开会" where asking: lead = "Is your meeting"
        case "有空" where asking: lead = "Are you free"
        case "出发": lead = asking ? "Are you leaving" : "You’re leaving"
        case "到公司": lead = asking ? "Will you be at the office" : "You’ll be at the office"
        default: return nil
        }
        return (lead + " " + at + " " + date + (asking ? "?" : "."), at, originalClock)
      }
      if rendezvous {
        let location: String
        switch event {
        case "在公司见面": location = " at the office"
        case "在会议室见面": location = " in the conference room"
        case "在地铁站见面": location = " at the subway station"
        default: location = ""
        }
        return (
          (asking ? "Are we meeting" : "We’re meeting") + location + " " + at + " " + date
            + (asking ? "?" : "."), at, originalClock
        )
      }
      let lead =
        meeting
        ? "We have a meeting"
          + (place == "office"
            ? " at the office" : place == "room" ? " in the conference room" : "") + " "
        : event == "见" ? "See you " : event == "起床" ? "We’re getting up " : ""
      if event.isEmpty { return (clock + " " + date, clock, originalClock) }
      return (lead + at + " " + date + ".", at, originalClock)
    case .ja:
      guard let day else { return nil }
      let clock = String(hour + 1) + "時" + (half ? "半" : "")
      let time = day.ja + (period == nil ? "" : morning ? "の午前" : "の午後") + clock
      let location = place == "room" ? "会議室で" : place == "office" ? "会社で" : ""
      let tail =
        meeting
        ? "に" + location + "会議があります。" : event == "见" ? "に会いましょう。" : event == "起床" ? "に起きます。" : ""
      return (time + tail, clock, originalClock)
    case .ko:
      guard let day else { return nil }
      let clock = String(hour + 1) + "시" + (half ? " 반" : "")
      let time = day.ko + (period == nil ? " " : morning ? " 오전 " : " 오후 ") + clock
      let location = place == "room" ? "회의실에서 " : place == "office" ? "회사에서 " : ""
      let tail =
        meeting
        ? "에 " + location + "회의가 있어요." : event == "见" ? "에 만나요." : event == "起床" ? "에 일어나요." : ""
      return (time + tail, clock, originalClock)
    case .zh: return nil
    }
  }
}
