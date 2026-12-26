import SwiftUI

/// Keep pointer samples local to the key grid so the rest of the keyboard
/// does not re-render on every movement.
struct GlideSurface<Content: View>: View {
  let enabled: Bool
  let accent: Color
  let finish: ([CGPoint], CGFloat) -> Void
  @ViewBuilder let content: () -> Content
  @State private var points = [CGPoint]()
  @GestureState private var tracking = false

  var body: some View {
    GeometryReader { geometry in
      let size = geometry.size
      content()
        .contentShape(Rectangle())
        .overlay {
          if let tip = points.last {
            Canvas { context, _ in
              var path = Path()
              path.addLines(points)
              for (width, opacity) in [(13.0, 0.18), (5.0, 0.83)] {
                context.stroke(
                  path, with: .color(accent.opacity(opacity)),
                  style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
              }
              context.fill(
                Path(ellipseIn: CGRect(x: tip.x - 6, y: tip.y - 6, width: 12, height: 12)),
                with: .color(accent))
            }.allowsHitTesting(false)
          }
        }
        .highPriorityGesture(
          DragGesture(minimumDistance: 16)
            .updating($tracking) { _, active, _ in active = true }
            .onChanged { gesture in
              let start = gesture.startLocation
              guard enabled,
                start.y < size.height * 2 / 3 || (start.x >= 48 && start.x < size.width - 48)
              else { return }
              if points.isEmpty { points.append(start) }
              if points.count == 255 {
                points = stride(from: 0, to: points.count, by: 2).map { points[$0] }
              }
              points.append(gesture.location)
            }
            .onEnded { gesture in
              defer { points.removeAll() }
              guard enabled, !points.isEmpty, size.width > 0, size.height > 0 else { return }
              points.append(gesture.location)
              finish(
                points.map { CGPoint(x: $0.x * 10 / size.width, y: $0.y * 3 / size.height) },
                size.width)
            }, including: enabled ? .all : .subviews
        )
        .onChange(of: tracking) { _, active in
          if !active { points.removeAll() }
        }
    }
  }
}

struct GlideBar: View {
  let choices: [GlideChoice]
  let waiting: Bool
  let colors: KeyColors
  let cancel: () -> Void
  let choose: (GlideChoice) -> Void

  var body: some View {
    HStack(spacing: 2) {
      if choices.isEmpty {
        Text(waiting ? "正在本机匹配候选词" : "再滑一次，或直接点按字母")
          .font(.subheadline).padding(.leading, 8).frame(maxWidth: .infinity, alignment: .leading)
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 1) {
            ForEach(choices, id: \.text) { item in
              Button {
                choose(item)
              } label: {
                Text(item.text).font(
                  .system(size: 17, weight: item == choices.first ? .semibold : .regular)
                )
                .padding(.horizontal, 12).frame(height: 33)
                .background(item == choices.first ? colors.cap : .clear, in: Capsule())
                .frame(height: 41).contentShape(Rectangle())
              }
            }
          }
        }.id(choices.first?.spelling)
      }
      Button(action: cancel) {
        Image(systemName: "xmark.circle.fill").font(.title3).frame(width: 42, height: 41)
      }.accessibilityLabel("取消滑行选词")
    }.padding(.leading, 9).frame(height: 41)
  }
}
