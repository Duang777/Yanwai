import SwiftUI

struct Setup: View {
  @State private var draft = ""
  @State private var settings = false
  @FocusState private var focused: Bool

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Masthead(title: "键盘与翻译", detail: "在聊天和写作时，随手学一句。")
          Button {
            settings = true
          } label: {
            HStack(spacing: 14) {
              Image(systemName: "cpu").font(.title2)
              VStack(alignment: .leading, spacing: 4) {
                Text("AI 翻译").font(.headline)
                Text("设备端模型或自定义服务").font(.subheadline)
              }
              Spacer()
              Image(systemName: "chevron.right")
            }.foregroundStyle(.white).padding(18)
              .background(Color.brand, in: RoundedRectangle(cornerRadius: 19))
          }
          VStack(alignment: .leading, spacing: 17) {
            step("1", "添加键盘", "设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 言外。")
            step("2", "切换到言外", "在输入框里长按地球键，选择「言外」。")
            step("3", "翻译与练习", "输入后点 AI，确认原句和翻译方式。点译文听读或练习。")
            if let settings = URL(string: UIApplication.openSettingsURLString) {
              Link("打开 App 设置", destination: settings).font(.headline).frame(minHeight: 40)
            }
          }.paperCard()
          TextField("在这里试试言外键盘", text: $draft, axis: .vertical)
            .lineLimit(1...3).focused($focused).autocorrectionDisabled().paperCard()
          VStack(alignment: .leading, spacing: 10) {
            Text("你的输入").font(.headline)
            Text("日常输入和查词无需完全访问。选择联网模型后，键盘需要完全访问，且只会在你逐次确认时发送预览文字。")
            Text("收藏默认只留在键盘里。勾选「同时加入表达本」，会在本机复制该条，之后两边分别记录复习进度。敏感信息请使用系统键盘。")
          }.font(.subheadline).foregroundStyle(Color.muted)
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
        }.padding(.horizontal, 22).padding(.bottom, 48)
      }.background(Mist()).scrollDismissesKeyboard(.interactively)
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
