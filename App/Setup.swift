import SwiftUI
import Translation

struct Setup: View {
  let store: StudyStore
  @State private var draft = ""
  @FocusState private var focused: Bool
  @State private var config: TranslationSession.Configuration?
  @State private var status = ""

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          Masthead(title: "键盘设置", detail: "换到哪个 App，都能边打边学。").padding(.horizontal, -20).padding(
            .bottom, -42)
          VStack(alignment: .leading, spacing: 16) {
            step("1", "添加键盘", "系统「设置」→ 通用 → 键盘 → 键盘 → 添加新键盘 → 言外。无需完全访问。")
            step("2", "切换到言外", "在聊天、搜索或写作输入框里，长按地球键，选择「言外」。")
            step("3", "换肤与学习语言", "点调色板换肤，点左侧切换语言。轻点译文可听慢速、练重点。")
            if let settings = URL(string: UIApplication.openSettingsURLString) {
              Link(destination: settings) { Text("打开 App 设置").pill(true) }
            }
          }.paperCard()
          VStack(alignment: .leading, spacing: 10) {
            Text("验证系统键盘").font(.title3.bold())
            Text("点下方输入框，切到言外，输入 wolaiba。选「我来吧」后，试试在键盘上切换语境。")
              .foregroundStyle(Color.muted)
            HStack {
              TextField("在这里打字", text: $draft, axis: .vertical)
                .lineLimit(1...3).focused($focused).autocorrectionDisabled()
              if !draft.isEmpty {
                Button {
                  draft = ""
                } label: {
                  Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("清空测试文字")
              }
            }.frame(minHeight: 50).padding(.horizontal, 14).background(
              Color.sheet, in: RoundedRectangle(cornerRadius: 16))
            Text("密码框和部分 App 会使用系统键盘。").font(.footnote).foregroundStyle(Color.muted)
          }
          VStack(alignment: .leading, spacing: 12) {
            Text("离线翻译").font(.title3.weight(.semibold))
            Text("在「学一句」选择方向。iOS 26 起，键盘可尝试使用已安装的系统翻译语言。没有语言包时仍可输入和查看内置例句。")
              .foregroundStyle(Color.muted)
            Button {
              status = "正在准备…"
              let new = TranslationSession.Configuration(
                source: .init(identifier: store.source.id),
                target: .init(identifier: store.target.id))
              if config == new { config?.invalidate() } else { config = new }
            } label: {
              Text("准备 \(store.source.name) → \(store.target.name)").pill()
            }
            if !status.isEmpty { Text(status).font(.footnote) }
          }.paperCard()
          Text("隐私与数据").font(.title3.bold())
          Text(
            "键盘只暂存本次输入的短片段，不记录完整聊天。点收藏时，内置例句只保存编号，自定义内容会在本机保存所选词对或句对。键盘与主 App 的收藏及偏好各自独立。敏感信息请使用系统键盘。"
          )
          .foregroundStyle(Color.muted)
          NavigationLink("词库与许可") {
            ScrollView {
              ForEach(["Jieba", "ECDICT", "CMUdict"], id: \.self) { name in
                Text(name).font(.headline)
                if let url = Bundle.main.url(forResource: name + "-LICENSE", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8)
                {
                  Text(text).font(.footnote).padding()
                }
              }
            }.navigationTitle("词库与许可")
          }
        }.padding(.horizontal, 20).padding(.bottom, 24)
      }.background(
        LinearGradient(
          colors: [Color.sky, Color.paper, Color.paper], startPoint: .top, endPoint: .bottom
        ).ignoresSafeArea()
      ).scrollDismissesKeyboard(.interactively)
        .toolbar {
          ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("完成") { focused = false }
          }
        }
        .translationTask(config, action: TranslationWork.action { message, _ in status = message })
    }
  }

  private func step(_ number: String, _ title: String, _ note: String) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Text(number).font(.system(size: 17, weight: .semibold, design: .serif))
        .frame(width: 28, height: 28).background(Color.butter, in: Circle())
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline)
        Text(note).font(.subheadline).foregroundStyle(Color.muted).fixedSize(
          horizontal: false, vertical: true)
      }
    }
  }
}
