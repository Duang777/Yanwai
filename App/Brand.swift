import SwiftUI

struct Wordmark: View {
  @Environment(\.appLook) private var look
  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: switchIcon).foregroundStyle(look.signal)
      Text("言外").font(.system(size: 22, weight: .heavy, design: look.font)).tracking(-0.6)
    }.foregroundStyle(look.tint)
  }
  private var switchIcon: String {
    switch look {
    case .voice: "waveform"
    case .library: "moon.stars.fill"
    case .post: "paperplane.fill"
    case .lemon: "circle.hexagongrid.fill"
    }
  }
}

struct Masthead: View {
  @Environment(\.appLook) private var look
  let title, detail: String
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Wordmark().font(.title3).padding(.bottom, 13)
      Text(title).font(.system(size: 30, weight: .bold, design: look.font)).tracking(-0.7)
      Text(detail).font(.subheadline).foregroundStyle(Color.muted)
    }.padding(.top, 20).padding(.bottom, 6).frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct Mist: View {
  @Environment(\.appLook) private var look
  var body: some View {
    ZStack(alignment: .topLeading) {
      look.paper
      if look == .lemon {
        Ellipse().fill(Color(rgb: 0xFFE500)).frame(width: 590, height: 420).offset(x: -154, y: -184)
      } else if look == .post {
        LinearGradient(
          colors: [Color(rgb: 0xD4E4FF), look.paper, Color(rgb: 0xF6F9FF)], startPoint: .top,
          endPoint: .bottom)
      }
    }.ignoresSafeArea()
  }
}

struct Pulse: View {
  let color: Color
  var playing = false
  @State private var raised = false
  var body: some View {
    HStack(spacing: 3) {
      ForEach(
        Array([6, 11, 15, 24, 39, 22, 14, 26, 18, 10, 34, 45, 32, 19, 11, 21, 13, 7].enumerated()),
        id: \.offset
      ) { index, h in
        Capsule().fill(color).frame(width: 3, height: CGFloat(h))
          .scaleEffect(x: 1, y: raised ? (index.isMultiple(of: 2) ? 0.48 : 1.2) : 1)
          .animation(
            playing ? .easeInOut(duration: 0.25).repeatForever(autoreverses: true) : nil,
            value: raised)
      }
    }.opacity(playing ? 1 : 0.85).accessibilityHidden(true)
      .onChange(of: playing) { _, value in raised = value }
  }
}

struct StampScene: View {
  var body: some View {
    Canvas { c, s in
      let w = s.width
      let h = s.height
      c.fill(
        Path(CGRect(origin: .zero, size: s)),
        with: .linearGradient(
          Gradient(colors: [Color(rgb: 0x86C6F9), Color(rgb: 0xFFE1BA)]), startPoint: .zero,
          endPoint: CGPoint(x: 0, y: h)))
      c.fill(
        Path(ellipseIn: CGRect(x: w * 0.44, y: h * 0.13, width: h * 0.5, height: h * 0.5)),
        with: .color(Color(rgb: 0xFF694B)))
      for i in 0...3 {
        let k = CGFloat(i)
        let path = Path { p in
          p.move(to: CGPoint(x: 0, y: h * (0.40 + k * 0.14)))
          p.addCurve(
            to: CGPoint(x: w, y: h * (0.33 + k * 0.16)),
            control1: CGPoint(x: w * 0.4, y: h * (i % 2 == 0 ? 1.3 : 0.04)),
            control2: CGPoint(x: w * 0.66, y: h * (i % 2 == 0 ? 0.24 : 1.3)))
          p.addLine(to: CGPoint(x: w, y: h))
          p.addLine(to: CGPoint(x: 0, y: h))
          p.closeSubpath()
        }
        c.fill(path, with: .color(Color(rgb: [0x7894D2, 0x366BCD, 0x185E72, 0x113970][i])))
      }
      for i in 0...4 {
        let x = w * (0.46 + CGFloat(i % 2) * 0.05)
        let y = h * (0.68 + CGFloat(i) * 0.075)
        c.stroke(
          Path { p in
            p.move(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x + w * 0.12, y: y))
          }, with: .color(.white.opacity(0.8)), lineWidth: 1.5)
      }
    }
  }
}

struct LookBanner: View {
  let look: AppLook
  let title: String
  var miniature = false
  var body: some View {
    Group {
      switch look {
      case .voice:
        HStack(spacing: 8) {
          Text(title).font(.system(size: miniature ? 19 : 31, weight: .bold)).tracking(-0.9)
          Spacer(minLength: 0)
          Pulse(color: look.signal).scaleEffect(miniature ? 0.52 : 0.91).frame(
            width: miniature ? 50 : 101)
        }.padding(.horizontal, miniature ? 10 : 0)
      case .library:
        HStack {
          Text(title).font(.system(size: miniature ? 19 : 31, weight: .semibold, design: .serif))
            .italic()
          Spacer()
          Image(systemName: "moon.fill").font(.system(size: miniature ? 22 : 36))
        }.padding(.horizontal, miniature ? 12 : 0)
      case .post:
        StampScene().overlay(alignment: .bottomLeading) {
          Text(title).font(.system(size: miniature ? 18 : 25, weight: .heavy, design: .rounded))
            .foregroundStyle(.white).shadow(radius: 2).padding(12)
        }.overlay(
          Rectangle().strokeBorder(
            Color.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, dash: [1, 9])))
      case .lemon:
        HStack {
          Text(title).font(.system(size: miniature ? 20 : 34, weight: .black)).tracking(-1.0)
          Spacer()
          Circle().fill(Color(rgb: 0xE2231A)).frame(width: miniature ? 18 : 27)
        }.padding(.horizontal, miniature ? 11 : 0)
      }
    }.frame(maxWidth: .infinity).frame(height: miniature ? 88 : look == .post ? 108 : 60)
      .foregroundStyle(look.tint).lineLimit(2).minimumScaleFactor(0.65)
  }
}

struct ThemeHub: View {
  @Binding var look: AppLook
  @State private var keyboard = false
  @State private var wardrobe = KeyboardWardrobe()
  @Environment(\.scenePhase) private var phase
  var body: some View {
    VStack(spacing: 16) {
      HStack {
        Text("主题").font(.system(size: 30, weight: .bold))
        Spacer()
        Text(keyboard ? wardrobe.name : look.rawValue).font(.subheadline).foregroundStyle(
          Color.muted)
      }
      Picker("范围", selection: $keyboard) {
        Text("主界面").tag(false)
        Text("键盘").tag(true)
      }.pickerStyle(.segmented)
      if keyboard {
        KeyboardStudio(wardrobe: wardrobe)
      } else {
        ScrollView {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
            ForEach(AppLook.allCases) { item in
              Button {
                look = item
              } label: {
                VStack(spacing: 10) {
                  VStack(spacing: 10) {
                    LookBanner(look: item, title: "Hello.", miniature: true)
                      .background(item == .lemon ? Color(rgb: 0xFFE500) : item.paper)
                    VStack(alignment: .leading, spacing: 6) {
                      Text("雨停了。").font(.subheadline.bold())
                      Text("The rain has stopped.").font(.system(size: 14, design: item.font))
                      HStack {
                        Image(systemName: "play.fill").font(.caption)
                        Spacer()
                        Image(systemName: "waveform")
                      }.padding(8).foregroundStyle(item.foreground).background(
                        item.tint, in: Capsule())
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                      .foregroundStyle(item == .library ? .white : .black)
                  }.background(item == .library ? Color(rgb: 0x103D3C) : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 17))
                    .overlay(
                      RoundedRectangle(cornerRadius: 17).stroke(
                        look == item ? look.tint : Color.secondary.opacity(0.18),
                        lineWidth: look == item ? 2 : 1))
                  HStack {
                    Text(item.rawValue).font(.subheadline.weight(.medium))
                    if item == look { Image(systemName: "checkmark.circle.fill") }
                  }
                }.padding(2)
              }.buttonStyle(.plain).accessibilityLabel(item.rawValue)
                .accessibilityAddTraits(look == item ? .isSelected : [])
            }
          }
        }
      }
    }
    .padding(.horizontal, 18).padding(.top, 16).background(Color.paper.ignoresSafeArea())
    .onChange(of: phase) { _, new in if new == .active { wardrobe.reload() } }
  }
}
