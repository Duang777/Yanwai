import SwiftUI

struct PredictionPanel: View {
  let typing: InputSession
  let colors: KeyColors
  let close: () -> Void
  @State private var draft: PredictionDraft
  @State private var failed = false

  init(draft: PredictionDraft, typing: InputSession, colors: KeyColors, close: @escaping () -> Void)
  {
    self.typing = typing
    self.colors = colors
    self.close = close
    _draft = State(initialValue: draft)
  }

  var body: some View {
    let options = draft.options
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label("联想接龙", systemImage: "text.append").font(.headline)
        Spacer()
        Button {
          draft.undo()
        } label: {
          Label("撤回", systemImage: "arrow.uturn.backward").frame(height: 40)
        }.disabled(draft.steps.isEmpty).opacity(draft.steps.isEmpty ? 0.4 : 1)
        Button("取消", action: close).frame(width: 56, height: 40)
      }
      ScrollView(.vertical) {
        var preview: AttributedString {
          var suffix = AttributedString(draft.suffix)
          suffix.backgroundColor = colors.marker
          return AttributedString(draft.original.suffix(24)) + suffix
        }
        Text(preview).font(.title3.weight(.semibold))
          .frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: 52)
      ScrollView {
        if options.isEmpty {
          Text("没有更多联想了，可以确认或撤回上一步。").font(.subheadline)
        } else {
          WordFlow(gap: 6) {
            ForEach(options) { option in
              Button {
                draft.append(option)
              } label: {
                Text(option.text.trimmingCharacters(in: .whitespaces))
                  .font(.body.weight(.medium)).padding(.horizontal, 13)
                  .frame(minWidth: 44, minHeight: 40)
                  .background(colors.cap, in: RoundedRectangle(cornerRadius: 11))
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }.id(draft.steps.count)
      Button {
        if typing.commitPrediction(draft) { close() } else { failed = true }
      } label: {
        Text(failed ? "输入位置已变，请返回键盘" : draft.steps.isEmpty ? "选词预览，再确认上屏" : "确认追加")
          .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
          .foregroundStyle(colors.inverse).background(colors.accent, in: Capsule())
      }.disabled(failed || draft.steps.isEmpty).opacity(draft.steps.isEmpty ? 0.55 : 1)
    }.padding(.horizontal, 12).padding(.vertical, 6)
  }
}

struct ReadingSwitches: View {
  let typing: InputSession
  let colors: KeyColors
  var body: some View {
    let ticket = typing.revision
    if typing.wordSwitches.count == 2 {
      HStack(spacing: 5) {
        ForEach(typing.wordSwitches) { item in
          if let next = item.choices.first {
            Button {
              typing.switchWord(item, to: next, at: ticket)
            } label: {
              HStack(spacing: 4) {
                Text(item.part.text).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                Image(systemName: "arrow.left.arrow.right").font(.caption2)
              }.padding(.horizontal, 5).frame(maxWidth: .infinity, minHeight: 32)
                .foregroundStyle(colors.inverse).background(colors.accent, in: Capsule()).frame(
                  height: 44)
            }.accessibilityLabel("将" + item.part.text + "换成" + next.text)
          }
        }
      }.padding(.horizontal, 6)
    } else {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(typing.wordSwitches) { item in
            HStack(spacing: 4) {
              Text(item.part.text).font(.subheadline.bold()).padding(.horizontal, 9).frame(
                height: 31
              )
              .foregroundStyle(colors.inverse).background(colors.accent, in: Capsule())
              .accessibilityLabel("已选" + item.part.text)
              Image(systemName: "arrow.left.arrow.right").font(.caption2)
              ForEach(item.choices, id: \.text) { word in
                Button {
                  typing.switchWord(item, to: word, at: ticket)
                } label: {
                  Text(word.text).font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .background(colors.cap, in: Capsule()).frame(height: 44)
                }.accessibilityLabel("将" + item.part.text + "换成" + word.text)
              }
            }
          }
        }.fixedSize(horizontal: true, vertical: false)
      }.padding(.horizontal, 6)
    }
  }
}
