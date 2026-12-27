import SwiftUI

struct Setup: View {
  private enum Demo: String, CaseIterable {
    case keypad = "九宫格"
    case glide = "滑行"
    case mixed = "混输"
    case next = "联想"
    var answer: String {
      switch self {
      case .keypad: "你好"
      case .glide: "你好"
      case .mixed: "我用 iPhone"
      case .next: "我想去博物馆看展"
      }
    }
    var title: String {
      switch self {
      case .keypad: "同一组数字可以有不同的读音。"
      case .glide: "手指不抬起，沿着拼音滑一遍。"
      case .mixed: "保持中文模式，试试一句中英混排。"
      case .next: "先打两个字，再点联想词把话说完。"
      }
    }
    var prompt: String {
      switch self {
      case .keypad: "中文键盘右上角点九宫格图标，依次按 64426，选「你好」。点 26 键可切回全键盘。"
      case .glide: "切到中文 26 键，从 n 连滑经过 i、h、a，在 o 松手，点选「你好」。"
      case .mixed: "全键盘连打 woyongiphone，九宫格按 969664 474663。点选「我用 iPhone」。"
      case .next: "输入 woxiang 或 9694264，选「我想」。再依次点「去」「博物馆」「看展」。"
      }
    }
    var tip: String {
      switch self {
      case .keypad: "上滑 2 至 9 键可指定字母。输入 966894754，再点「1 简拼」，试试「我们明天在公司开会」。"
      case .glide: "英文模式试试 hello。松手后按空格确认，按删除取消。"
      case .mixed: "九宫格点「字母」可临时输入英文，点「中」返回。"
      case .next: "点「接龙」能预览和撤回联想词，确认后再追加到原文。"
      }
    }
  }
  @State private var drafts = [Demo: String]()
  @State private var demo = Demo.keypad
  private var draft: String { drafts[demo] ?? "" }
  @State private var settings = false
  @FocusState private var focused: Bool

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          if focused {
            VStack(alignment: .leading, spacing: 8) {
              Text("试打一下").font(.largeTitle.bold())
              Text(demo.title).font(.subheadline)
                .foregroundStyle(Color.muted)
            }.padding(.top, 18)
          } else {
            Masthead(title: "键盘与翻译", detail: "在聊天和写作时，随手学一句。")
            Button {
              settings = true
            } label: {
              HStack(spacing: 14) {
                Image(systemName: "cpu").font(.title2)
                VStack(alignment: .leading, spacing: 4) {
                  Text("AI 翻译与私教").font(.headline)
                  Text("设备端模型或自定义服务").font(.subheadline)
                }
                Spacer()
                Image(systemName: "chevron.right")
              }.foregroundStyle(.white).padding(18)
                .background(Color.brand, in: RoundedRectangle(cornerRadius: 19))
            }
            NavigationLink {
              WordBook()
            } label: {
              HStack(spacing: 12) {
                Image(systemName: "character.book.closed").font(.title2)
                VStack(alignment: .leading, spacing: 4) {
                  Text("个人词库").font(.headline)
                  Text("人名、地点和自定义短码").font(.subheadline).foregroundStyle(Color.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
              }.foregroundStyle(Color.ink).paperCard()
            }
            VStack(alignment: .leading, spacing: 17) {
              step("1", "添加键盘", "设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 言外。")
              step("2", "切换到言外", "在输入框里长按地球键，选择「言外」。")
              step("3", "翻译与练习", "输入后点 AI，确认原句和翻译方式。点译文听读或练习。")
              if let settings = URL(string: UIApplication.openSettingsURLString) {
                Link("打开 App 设置", destination: settings).font(.headline).frame(minHeight: 40)
              }
            }.paperCard()
          }
          VStack(alignment: .leading, spacing: 13) {
            let passed =
              draft.replacingOccurrences(of: " ", with: "")
              == demo.answer.replacingOccurrences(of: " ", with: "")
            Picker("键盘试打", selection: $demo) {
              ForEach(Demo.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Text(demo.prompt).font(.subheadline)
            HStack {
              TextField(
                "在这里试打", text: Binding(get: { draft }, set: { drafts[demo] = $0 }), axis: .vertical
              )
              .lineLimit(1...3)
              .focused($focused).autocorrectionDisabled()
              if passed {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                  .accessibilityLabel("试打成功")
              }
              if !draft.isEmpty {
                Button {
                  drafts[demo] = ""
                  focused = true
                } label: {
                  Image(systemName: "xmark.circle.fill").frame(width: 38, height: 40)
                }.accessibilityLabel("清除试打内容")
              }
            }.padding(.horizontal, 12).frame(minHeight: 48).background(
              Color.fog, in: RoundedRectangle(cornerRadius: 13))
          }.paperCard()
          if focused {
            Label(
              demo.tip,
              systemImage: "lightbulb"
            )
            .font(.subheadline).foregroundStyle(Color.muted)
          } else {
            VStack(alignment: .leading, spacing: 10) {
              Text("你的输入").font(.headline)
              Text("日常输入和查词无需完全访问。选择联网模型后，键盘需要完全访问，且只会在你逐次确认时发送预览文字。")
              Text("收藏默认只留在键盘里。勾选「同时加入表达本」，会在本机复制该条，之后两边分别记录复习进度。敏感信息请使用系统键盘。")
            }.font(.subheadline).foregroundStyle(Color.muted)
            NavigationLink("词库与许可") {
              ScrollView {
                ForEach(["Jieba", "ECDICT", "CMUdict"], id: \.self) { name in
                  Text(name).font(.headline)
                  if let url = Bundle.main.url(
                    forResource: name + "-LICENSE", withExtension: "txt"),
                    let text = try? String(contentsOf: url, encoding: .utf8)
                  {
                    Text(text).font(.footnote).padding()
                  }
                }
              }.navigationTitle("词库与许可")
            }
          }
        }.padding(.horizontal, 22).padding(.bottom, focused ? 6 : 48)
      }.clipped().background(Mist()).scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $settings) { ModelSettings() }
        .toolbar {
          ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("完成") { focused = false }
          }
        }
    }
  }

  private func step(_ number: String, _ title: String, _ note: String) -> some View {
    HStack(alignment: .top, spacing: 14) {
      Text(number).font(.body.monospacedDigit().bold()).foregroundStyle(Color.deep)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline)
        Text(note).font(.subheadline).foregroundStyle(Color.muted).fixedSize(
          horizontal: false, vertical: true)
      }
    }
  }
}
