// Run with macOS Swift, passing jieba 0.42.1's dict.txt as the only argument.
import Foundation

let source = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
var words = [String: Int]()
for line in source.split(separator: "\n") {
  let parts = line.split(separator: " ")
  guard parts.count >= 2, let freq = Int(parts[1]), parts[0].count <= 5,
    parts[0].unicodeScalars.allSatisfy({ (0x4e00...0x9fff).contains($0.value) }),
    freq >= 100 || parts[0].count == 1
  else { continue }
  words[String(parts[0])] = freq
}
let common =
  "我来吧 我来 这顿我请 咖啡我请 我请 你好 你好吗 最近怎么样 好久不见 我快到了 快到了 我在路上了 在路上 别着急 慢慢来 没关系 没问题 等一下 我都可以 随便 都行 辛苦了 我先走了 谢谢 谢谢你 不客气 对不起 下次见 明天见 晚安 早上好 早安 下午好 晚上好 吃饭了吗 多少钱 买单 再见 加油 我想你 我爱你 我想喝咖啡 咖啡 帮个忙 不好意思 今天有空吗 改天吧 回头聊 我迟到了 我马上到 等等我 我知道了 是我的错 我先来 我来处理 你在哪 今天 明天 输入法 英语 日语 韩语 中文 中国 北京 上海 我想 我想去 想去 我要去 我想吃 我想喝 我想买 我喜欢 你喜欢 我们去 下周 下午 明天下午 明天早上 今天下午 电影院 超市 图书馆 公园 咖啡馆 博物馆 健身房 机场 地铁 车站 银行 餐厅 办公室 火车站 雨伞 酒店 动物园 海边 书店 周末 草莓 可以 可以吗 可以帮我 帮我 你能 能不能 请帮我 开窗 开一下窗 开门 关窗 关门 一下 下班 上班 开会 会议 到家 到了 等我 等会儿 稍等一下 收到了 好的 好呀 没事 什么时候 在吗 在哪里 一会儿 马上 马上就到 方便吗 有空 我们一起 去吃饭 吃什么 谢谢啦 麻烦你 发给我 帮忙 看一下 记得 提醒我 辛苦啦 明天晚上 今天晚上 我晚点到 一会儿见 回家 早点休息 注意安全 慢点 路上小心 我到了 我去 我还在 回头见 拜拜 这边 这样 那个 真的 太好了 可以的 这会儿 我这边 谢谢你们 早餐 午饭 晚饭 想不想 喝水 联系我 发消息 打电话 给你 给我 一起去 拜托了"
  .split(separator: " ")
for word in common { words[String(word)] = 1_000_000 }

// Include conversational combinations that a segmented corpus rarely contains as a single row.
let chat =
  "你好 为什么 谢谢 我知道了 我在路上了 我想去博物馆 我想去公园 我想去图书馆 我想喝咖啡 帮我开窗 没问题 我马上到 我快到了 今天有空吗 啥时候 什么时候 你在干嘛 在干嘛 干什么 怎么办 怎么了 不知道 对不起 没关系 不客气 谢谢你 辛苦了 可以吗 我爱你 我想你 明天见 下次见 等一下 等等我 不好意思 打电话 回头聊 回头见 马上到 到家了 早点休息 晚安 早上好 好的 收到 好久不见 你在哪 我到了 你好吗 周末愉快 新年快乐 生日快乐 我来吧 我都可以 我先走了 稍等一下 稍等 我明天想去图书馆 我用 我在 我有 你用 我们用 帮我看 我是 我们是 我要 我想要 我正在 你是 你会 我觉得 我可以 我要用 我需要 可以用 用一下 看看 给你发 明天上午 明天下午 开始 出发 我们明天见 我们明天开会 一起吃饭 去吃饭 去吃饭吗 去公园 去公司 我爱你 我也爱你 我也想你 我等你 发个 发我 传个 传给我 传给你 发给他 开个 开个会 明天开会 明天见面 今天开会 今天下午开会 下午开会 开会时间 九点开会 我到了吗 我回来了 待会见 刚到家 路上堵车 晚点聊 到哪了 马上回来 去公司 见面 打开 下载 安装 更新 查看 回复 查收 文件 文档 邮件 报告 版本 链接 会议 线上 线下 问题 手机 电脑 试试 试一下 请问 麻烦发一下 在路上了"
  .split(separator: " ")
for (i, word) in chat.enumerated() { words[String(word)] = 2_000_000 - i }
// Apply word readings before generating either full spellings or abbreviations.
var readings = [String: String]()
for line in try String(contentsOfFile: "Resources/Readings.tsv", encoding: .utf8).split(
  separator: "\n")
{
  let pair = line.split(separator: "\t")
  precondition(pair.count == 2 && pair[1].split(separator: " ").count == pair[0].count)
  let text = String(pair[0])
  readings[text] = String(pair[1])
  if words[text] == nil { words[text] = 100 }
}
var shortcuts = [String: [String]]()
let buildShortcuts = CommandLine.arguments.dropFirst(2).first == "--shortcuts"
var index = [String: [String]]()
for (word, _) in words.sorted(by: { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value })
{
  guard let latin = readings[word] ?? word.applyingTransform(.mandarinToLatin, reverse: false)
  else { continue }
  let romanized = latin.replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
    .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    .lowercased()
  let py = romanized.filter { $0.isASCII && $0.isLetter }
  if buildShortcuts {
    let syllables = romanized.split(separator: " ")
    guard syllables.count == word.count, (2...8).contains(word.count),
      syllables.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isLetter } })
    else { continue }
    let n = syllables.count
    let masks =
      words[word, default: 0] >= 10000
      ? Array(1..<(1 << n)) : [(1 << n) - 1, 1, 1 << (n - 1)]
    for mask in Set(masks) {
      var key = ""
      for (i, part) in syllables.enumerated() {
        key += (mask & (1 << i) == 0 ? part : part.prefix(1))
      }
      guard key != py, (shortcuts[key]?.count ?? 0) < 12,
        shortcuts[key]?.last != word
      else { continue }
      shortcuts[key, default: []].append(word)
    }
    continue
  }
  if !py.isEmpty { index[py, default: []].append(word) }
}
for (py, word) in [
  "dizhi": "地址", "difang": "地方", "yinhang": "银行", "ditie": "地铁", "ditiezhan": "地铁站",
  "liaojie": "了解",
  "bang": "帮", "xiang": "想", "ke": "可", "ni": "你", "hai": "还", "huan": "还", "xing": "行",
  "hang": "行", "de": "的", "le": "了", "ma": "吗", "shi": "是",
  "ta": "他", "na": "那", "zai": "在", "wo": "我", "lv": "绿", "nv": "女", "bu": "不",
  "ba": "吧", "wolaiba": "我来吧", "wodoukeyi": "我都可以", "wokuaidaole": "我快到了",
  "wozailushangle": "我在路上了", "chifanlema": "吃饭了吗", "zhe": "这",
] {
  let key = py
  index[key] = [word] + (index[key] ?? []).filter { $0 != word }
}
if buildShortcuts { index = shortcuts }
for py in index.keys.sorted() { print(py + "\t" + index[py]!.joined(separator: " ")) }
