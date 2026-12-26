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
  "我来吧 我来 这顿我请 咖啡我请 我请 你好 你好吗 最近怎么样 好久不见 我快到了 快到了 我在路上了 在路上 别着急 慢慢来 没关系 没问题 等一下 我都可以 随便 都行 辛苦了 我先走了 谢谢 谢谢你 不客气 对不起 下次见 明天见 晚安 早上好 早安 下午好 晚上好 吃饭了吗 多少钱 买单 再见 加油 我想你 我爱你 我想喝咖啡 咖啡 帮个忙 不好意思 今天有空吗 改天吧 回头聊 我迟到了 我马上到 等等我 我知道了 是我的错 我先来 我来处理 你在哪 今天 明天 输入法 英语 日语 韩语 中文 中国 北京 上海 我想 我想去 想去 我要去 我想吃 我想喝 我想买 我喜欢 你喜欢 我们去 下周 下午 明天下午 明天早上 今天下午 电影院 超市 图书馆 公园 咖啡馆 博物馆 健身房 机场 地铁 车站 银行 餐厅 办公室 火车站 雨伞 酒店 动物园 海边 书店 周末 草莓"
  .split(separator: " ")
for word in common { words[String(word)] = 1_000_000 }
var index = [String: [String]]()
for (word, _) in words.sorted(by: { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value })
{
  guard let latin = word.applyingTransform(.mandarinToLatin, reverse: false) else { continue }
  let py = latin.replacingOccurrences(of: "[üǖǘǚǜ]", with: "v", options: .regularExpression)
    .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    .lowercased().filter { $0.isASCII && $0.isLetter }
  if !py.isEmpty { index[py, default: []].append(word) }
}
for (py, word) in [
  "hai": "还", "huan": "还", "xing": "行", "hang": "行", "de": "的", "le": "了", "ma": "吗", "shi": "是",
  "ta": "他", "na": "那", "zai": "在", "wo": "我", "ni": "你", "lv": "绿", "nv": "女", "bu": "不",
  "ba": "吧", "wolaiba": "我来吧", "wodoukeyi": "我都可以", "wokuaidaole": "我快到了",
  "wozailushangle": "我在路上了", "chifanlema": "吃饭了吗", "zhe": "这",
] {
  let key = py
  index[key] = [word] + (index[key] ?? []).filter { $0 != word }
}
for py in index.keys.sorted() { print(py + "\t" + index[py]!.joined(separator: " ")) }
