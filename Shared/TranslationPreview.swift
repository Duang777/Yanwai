import SwiftUI

struct TranslationPreview: View {
  let job: TranslationJob
  let confirm: () -> Void
  let cancel: () -> Void
  var settings: (() -> Void)? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label("AI 翻译", systemImage: "character.bubble").font(.headline)
        Spacer()
        if let input = job.preview {
          Text(input.source.name + " → " + input.target.name).font(.subheadline)
        }
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 9) {
          if let input = job.preview {
            Text(input.text).font(.body.weight(.medium)).fixedSize(
              horizontal: false, vertical: true)
            if let service = job.service {
              Text("仅将以上文字和翻译要求发送至 \(service.destination)（\(service.model)）。")
                .font(.footnote).foregroundStyle(.secondary)
            } else {
              Text("使用设备端模型，不会上传原文。").font(.footnote).foregroundStyle(.secondary)
            }
          }
          if let error = job.error { Text(error).font(.subheadline) }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      HStack(spacing: 12) {
        Button(action: cancel) { Text("取消").pill() }
        if job.preview != nil {
          Button(action: confirm) {
            if job.busy {
              ProgressView().tint(.white).pill(true)
            } else {
              Text(job.service == nil ? "本机翻译" : "同意并翻译").pill(true)
            }
          }.disabled(job.busy)
        } else if let settings {
          Button(action: settings) { Text("配置服务").pill(true) }
        }
      }
    }
  }
}
