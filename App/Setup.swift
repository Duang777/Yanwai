import SwiftUI
import Translation

struct Setup: View {
  let store: StudyStore
  @State private var preview = false
  @State private var config: TranslationSession.Configuration?
  @State private var status = ""

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          VStack(alignment: .leading, spacing: 18) {
            Text("让言外陪你打字").font(.title2.bold())
            Text("1　打开系统「设置」→「通用」→「键盘」→「键盘」。")
            Text("2　点「添加新键盘」，选择「言外」。无需打开完全访问。")
            Text("3　回到输入框，长按地球键切到「言外」。点译文左侧切换学习语言。")
            Button {
              preview = true
            } label: {
              Text("先试用键盘").pill(true)
            }
            Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
              Text("打开 App 设置").pill()
            }
          }.paperCard()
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
          Text("键盘只暂存本次输入的短片段，不记录完整聊天。收藏保存内置例句编号和学习状态。键盘与主 App 的收藏及偏好各自独立。敏感信息请使用系统键盘。")
            .foregroundStyle(Color.muted)
          NavigationLink("词库与许可") {
            ScrollView {
              Text("拼音索引基于 jieba 0.42.1 词典生成。").padding()
              if let url = Bundle.main.url(forResource: "Jieba-LICENSE", withExtension: "txt"),
                let text = try? String(contentsOf: url, encoding: .utf8)
              {
                Text(text).font(.footnote).padding()
              }
            }.navigationTitle("词库与许可")
          }
        }.padding(20)
      }.background(Color.paper).navigationTitle("键盘")
        .sheet(isPresented: $preview) { TryKeyboard(store: store) }
        .translationTask(config) { session in
          do {
            try await session.prepareTranslation()
            status = "语言已就绪。"
          } catch { status = "未完成。请检查设备和语言支持，或稍后重试。" }
        }
    }
  }
}

struct TryKeyboard: View {
  let store: StudyStore
  @State private var typing = Typing()
  @State private var text = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("试用键盘").font(.title2.bold())
        Spacer()
        Button("完成") { dismiss() }
      }.padding(.horizontal, 20)
      Text(store.source == .zh ? "输入 wolaiba，选择「我来吧」，再切换不同场景。" : "试试输入 It’s on me 或 Hello。")
        .foregroundStyle(Color.muted).padding(.horizontal, 20)
      ScrollView {
        Text(text.isEmpty ? "在下方键盘打字" : text).font(.title2)
          .foregroundStyle(text.isEmpty ? Color.muted : .ink).paperCard().padding(.horizontal, 20)
      }
      Button("清空") {
        text = ""
        typing.clear()
      }.padding(.horizontal, 20)
      KeyboardView(typing: typing, store: store).frame(height: 304)
    }
    .padding(.top, 24).background(Color.paper)
    .onAppear {
      typing.insert = { text += $0 }
      typing.delete = { if !text.isEmpty { text.removeLast() } }
    }
    .onDisappear {
      typing.insert = { _ in }
      typing.delete = {}
    }
  }
}
