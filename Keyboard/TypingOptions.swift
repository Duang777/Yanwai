import SwiftUI

struct TypingOptions: View {
  @Bindable var typing: InputSession
  let colors: KeyColors
  let close: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Label("输入偏好", systemImage: "keyboard").font(.headline)
        Spacer()
        Button("完成", action: close).frame(width: 55, height: 40)
          .background(colors.accent, in: Capsule()).foregroundStyle(colors.inverse)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          Picker("中文键盘", selection: $typing.nineKeys) {
            Text("26 键全拼").tag(false)
            Text("九宫格").tag(true)
          }.pickerStyle(.segmented)
          row(
            "学习九宫格选词", "同码连续点选两次后优先显示。简拼会记住手选开头和部分改词搭配，如「发个邮件」。只存本机，关闭即清除。", $typing.learnNineKeys)
          if typing.learnNineKeys {
            Button("清除九宫格偏好（\(typing.habitCount)）") { typing.clearHabits() }
              .frame(minHeight: 38).disabled(typing.habitCount == 0)
          }
          row("26 键滑行输入", "连滑拼音或英文，松手预览，点候选或按空格确认。", $typing.glideEnabled)
          row("长句纠错", "停顿时检查漏键、多键、按反或邻键错误。较长的全拼可同时检查两处。", $typing.repairEnabled)
          row("智能联想", "根据前半句推荐后续内容。输入两个字母或数字后，可点顶栏接上整段。", $typing.predictionsEnabled)
          if typing.predictionsEnabled {
            row("常用搭配优先", "同一开头点选两次相同联想词后优先显示。只在本机记词表位置和次数，关闭即清除。", $typing.rememberPairs)
            if typing.rememberPairs {
              Button("清除搭配偏好（\(typing.preferredPairCount)）") { typing.resetPairs() }
                .frame(minHeight: 40).disabled(typing.preferredPairCount == 0)
            }
            row("联想常用语", "输入开头时提示已保存的常用语，仅在本机使用。", $typing.personalSuggestions)
          }
          row("中英文混输", "输入 woyongiphone 可选「我用 iPhone」。", $typing.mixedInput)
          if typing.mixedInput { row("中英文间加空格", "只在新输入的中文和英文交界处加空格。", $typing.mixedSpacing) }
          row("简拼与混拼", "26 键可直接混打，如 wommingt（我们明天）。输入 4 键后也可点「简拼」。", $typing.abbreviations)
          row("模糊音", "开头 z / zh、c / ch、s / sh、n / l，末尾前后鼻音", $typing.fuzzy)
          row("记住常选词", "连续两次点选同一个全拼备选词后优先显示。仅存本机词典位置，关闭即清除。", $typing.rememberChoices)
          if typing.rememberChoices {
            Button("清除选词偏好（\(typing.rememberedCount)）") { typing.resetRanking() }
              .frame(minHeight: 40).disabled(typing.rememberedCount == 0)
          }
          Text("左右滑动空格可修改拼音，点 × 取消整段。").font(.footnote).opacity(0.8)
        }
      }
    }.padding(.horizontal, 14).padding(.vertical, 8)
  }

  private func row(_ title: String, _ subtitle: String, _ value: Binding<Bool>) -> some View {
    Toggle(isOn: value) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.subheadline.bold())
        Text(subtitle).font(.caption).opacity(0.78).fixedSize(horizontal: false, vertical: true)
      }
    }.tint(colors.accent).padding(10)
      .background(colors.cap, in: RoundedRectangle(cornerRadius: 13))
  }
}
