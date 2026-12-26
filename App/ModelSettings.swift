import SwiftUI

struct ModelSettings: View {
  @Environment(\.dismiss) private var dismiss
  @State private var address = ""
  @State private var model = ""
  @State private var key = ""
  @State private var structured = false
  @State private var error = ""
  @State private var saved: ModelService?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Label(saved.map { $0.model + " · " + $0.destination } ?? "设备端 AI", systemImage: "cpu")
          if saved != nil {
            Button("移除连接并切回设备端", role: .destructive) {
              do {
                try ModelVault.save(nil)
                saved = nil
                structured = false
                address = ""
                model = ""
                key = ""
                error = ""
              } catch { self.error = error.localizedDescription }
            }
          }
        } header: {
          Text("当前 AI 服务")
        } footer: {
          Text("设备端翻译需要 iOS 26 和可用的 Apple 智能。设备不支持时，可连接你信任的模型服务。")
        }
        Section {
          TextField("https://…/v1/chat/completions", text: $address).keyboardType(.URL).onChange(
            of: address
          ) { _, _ in key = "" }
          TextField("模型名称", text: $model)
          SecureField("API 密钥（如需要）", text: $key)
          #if DEBUG && targetEnvironment(simulator)
            Button("填入 Mac 本机私教测试配置") {
              address = "http://127.0.0.1:18736/v1/chat/completions"
              model = "qwen-local"
              structured = true
              key = ""
            }
            Button("填入 Mac 本机 HY-MT 测试配置") {
              address = "http://127.0.0.1:18735/v1/chat/completions"
              model = "hy-mt-local"
              structured = false
              key = ""
            }
          #endif
          Toggle("私教结构化输出", isOn: $structured)
          Button("保存连接") {
            do {
              let keepKey =
                address == saved?.endpoint.absoluteString && model == saved?.model && key.isEmpty
              let info = try ModelService(
                address: address, model: model, key: keepKey ? saved?.key ?? "" : key,
                structuredTutor: structured)
              try ModelVault.save(info)
              guard try ModelVault.read() == info else { throw AIError.storage }
              key = ""
              dismiss()
            } catch { self.error = error.localizedDescription }
          }
        } header: {
          Text("兼容 Chat Completions 的服务")
        } footer: {
          Text("仅当服务支持 JSON Schema 时开启。地址和模型不变时，密钥留空将沿用原密钥。移除连接可清除密钥。")
        }.textInputAutocapitalization(.never).autocorrectionDisabled()
        if !error.isEmpty { Text(error).foregroundStyle(Color.red) }
        Section("数据与权限") {
          Text("点按确认后才会发送预览中的文字和翻译或教学要求。服务商可能保留请求或按量计费，请先了解其政策。")
          Text("在其他 App 使用联网翻译，还要在系统的言外键盘设置中打开完全访问。普通打字和离线学习不需要此权限。AI 私教需要通用对话模型。")
        }
      }.navigationTitle("AI 设置").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() } }
        .onAppear {
          do {
            saved = try ModelVault.read()
            structured = saved?.structuredTutor == true
            address = saved?.endpoint.absoluteString ?? ""
            model = saved?.model ?? ""
          } catch { self.error = error.localizedDescription }
        }
    }
  }
}
