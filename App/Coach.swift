import SwiftUI

struct Coach: View {
  let request: TutorRequest
  let store: StudyStore
  @Environment(\.dismiss) private var dismiss
  @State private var message: String?
  @State private var settings = false

  var body: some View {
    VStack(spacing: 0) {
      TutorPanel(request: request, close: { dismiss() }) { lesson in
        let added = store.addCopy(
          Card(lesson, from: request.input.source, to: request.input.target))
        message = added ? "已加入表达本" : "这条已在表达本里"
      }.id(settings)
      Button("AI 设置") { settings = true }.frame(minHeight: 44)
    }.presentationBackground(Color.sheet)
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      .sheet(isPresented: $settings) { ModelSettings() }
      .alert(
        message ?? "",
        isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
      ) {
        Button("好") { message = nil }
      }
  }
}
