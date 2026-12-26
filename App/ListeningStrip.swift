import SwiftUI

/// A real lesson sits behind the theme's voice control. The bars indicate activity, not audio samples.
struct ListeningStrip: View {
  @Environment(\.appLook) private var look
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var player = Pronouncer()
  let lesson: Lesson
  let source, target: Language
  let open: () -> Void

  private var night: Bool { look == .library }
  var body: some View {
    HStack(spacing: 14) {
      Button {
        player.play(.sentence, text: lesson.text(target), language: target)
      } label: {
        Image(systemName: player.mode == nil ? "play.fill" : "stop.fill")
          .font(.system(size: 18, weight: .medium))
          .foregroundStyle(look == .lemon ? .white : night ? .black : look.signal)
          .frame(width: 47, height: 47).background(
            look == .lemon ? look.signal : night ? look.tint : Color.white, in: Circle())
      }.accessibilityLabel(player.mode == nil ? "朗读例句" : "停止朗读")
      Button(action: open) {
        VStack(alignment: .leading, spacing: 5) {
          Text(lesson.text(target)).font(.system(size: 22, weight: .bold, design: look.font))
            .lineLimit(2).minimumScaleFactor(0.8)
          Text(lesson.text(source)).font(.subheadline).opacity(0.78)
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      Pulse(color: look.signal, playing: player.speaking && !reduceMotion)
        .scaleEffect(0.73).frame(width: 78)
        .onTapGesture { player.play(.sentence, text: lesson.text(target), language: target) }
    }.buttonStyle(.plain).foregroundStyle(night ? .white : Color.ink)
      .padding(.horizontal, 15).frame(minHeight: 87)
      .background(background, in: RoundedRectangle(cornerRadius: look == .lemon ? 5 : 18))
      .onDisappear { player.stop() }
      .onChange(of: target) { player.stop() }
      .onChange(of: source) { player.stop() }
  }

  private var background: Color {
    switch look {
    case .voice: Color(rgb: 0xFFEAE1)
    case .library: Color(rgb: 0x0F4A47)
    case .post: Color(rgb: 0xFDFEFF)
    case .lemon: Color(rgb: 0xFFF5AE)
    }
  }
}
