import SwiftUI

/// Small vector illustration that scales without loading a bitmap in the keyboard process.
struct Finch: View {
  var body: some View {
    Canvas { ctx, size in
      ctx.scaleBy(x: size.width / 120, y: size.height / 120)
      let ink = Color(red: 0.07, green: 0.23, blue: 0.22)
      let mint = Color(red: 0.25, green: 0.82, blue: 0.68)
      let gold = Color(red: 1, green: 0.72, blue: 0.25)
      func paint(_ shape: Path, _ color: Color, _ width: CGFloat = 2.8) {
        ctx.fill(shape, with: .color(color))
        if width > 0 {
          ctx.stroke(shape, with: .color(ink), style: .init(lineWidth: width, lineJoin: .round))
        }
      }
      func oval(
        _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color,
        _ stroke: CGFloat = 0
      ) {
        paint(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), color, stroke)
      }
      oval(20, 104, 84, 9, ink.opacity(0.14))
      oval(34, 99, 16, 10, gold, 2.5)
      oval(68, 99, 16, 10, gold, 2.5)
      paint(
        Path { p in
          p.move(to: .init(x: 80, y: 77))
          p.addQuadCurve(to: .init(x: 112, y: 65), control: .init(x: 96, y: 78))
          p.addQuadCurve(to: .init(x: 78, y: 95), control: .init(x: 111, y: 92))
          p.closeSubpath()
        }, mint)
      oval(17, 14, 81, 87, .white, 3)
      paint(
        Path(roundedRect: CGRect(x: 14, y: 48, width: 86, height: 55), cornerRadius: 26), .white, 0)
      oval(15, 27, 85, 78, .white, 3)
      oval(19, 24, 77, 49, .white)
      for x: CGFloat in [34, 62] {
        oval(x, 48, 7.6, 10, ink)
        oval(x + 1.3, 49, 2.8, 3, .white)
      }
      oval(24, 60, 13, 7, .pink.opacity(0.36))
      oval(67, 60, 13, 7, .pink.opacity(0.36))
      oval(45, 56, 13, 8, gold, 2)
      let arc = Path { p in
        p.move(to: .init(x: 14, y: 56))
        p.addCurve(
          to: .init(x: 96, y: 56), control1: .init(x: 12, y: -4), control2: .init(x: 92, y: -5))
      }
      ctx.stroke(arc, with: .color(ink), lineWidth: 10)
      ctx.stroke(arc, with: .color(mint), lineWidth: 5)
      for x: CGFloat in [6, 84] {
        paint(Path(roundedRect: CGRect(x: x, y: 45, width: 18, height: 30), cornerRadius: 8), mint)
        paint(
          Path(roundedRect: CGRect(x: x + 4, y: 50, width: 4, height: 17), cornerRadius: 2),
          .white.opacity(0.55), 0)
      }
      for flip in [false, true] {
        let book = Path { p in
          p.move(to: .init(x: 51, y: 81))
          p.addQuadCurve(to: .init(x: 22, y: 74), control: .init(x: 37, y: 72))
          p.addLine(to: .init(x: 27, y: 98))
          p.addQuadCurve(to: .init(x: 51, y: 105), control: .init(x: 43, y: 98))
          p.closeSubpath()
        }
        paint(
          flip ? book.applying(.init(a: -1, b: 0, c: 0, d: 1, tx: 102, ty: 0)) : book, gold, 2.5)
      }
      oval(15, 79, 16, 14, .white, 2.6)
      oval(70, 80, 18, 14, .white, 2.6)
    }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
  }
}

struct Meadow: View {
  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      LinearGradient(colors: [Color.sky, Color.haze], startPoint: .top, endPoint: .bottom)
      Canvas { ctx, size in
        let w = size.width
        let h = size.height
        func oval(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
          ctx.fill(
            Path(ellipseIn: CGRect(x: x, y: y, width: width, height: height)), with: .color(color))
        }
        for x in [w * 0.58, w * 0.92] {
          let y = h - (x > w * 0.8 ? 161 : 133)
          oval(x, y, 43, 13, .white.opacity(0.75))
          oval(x + 12, y - 9, 20, 20, .white.opacity(0.75))
        }
        oval(-100, h - 51, w * 0.94, 133, Color.meadow.opacity(0.45))
        oval(w * 0.32, h - 69, w, 170, Color.meadow)
        oval(-40, h - 31, w * 0.95, 130, Color.turf)
        for (x, y) in [(w - 157, h - 52), (w - 21, h - 54), (w * 0.41, h - 30), (w * 0.14, h - 28)]
        {
          let stem = Path { p in
            p.move(to: .init(x: x, y: y))
            p.addLine(to: .init(x: x + 2, y: y + 24))
          }
          ctx.stroke(stem, with: .color(Color.deep), lineWidth: 1.7)
          oval(x - 7, y + 9, 8, 5, Color.deep)
          oval(x + 2, y + 13, 7, 4, Color.deep)
          for a in 0..<5 {
            let r = Double(a) * .pi * 2 / 5
            oval(x + cos(r) * 5 - 3.4, y + sin(r) * 5 - 3.4, 7, 7, .white)
          }
          oval(x - 3, y - 3, 6, 6, .orange)
        }
      }
      Finch().frame(width: 123, height: 123).rotationEffect(.degrees(5))
        .padding(.bottom, 31).padding(.trailing, 26)
    }.accessibilityHidden(true)
  }
}

struct Masthead: View {
  let title: String
  let detail: String
  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Meadow().ignoresSafeArea(edges: .top)
      VStack(alignment: .leading, spacing: 9) {
        Text(title).font(.system(size: 32, weight: .heavy, design: .rounded)).tracking(-0.8)
          .lineLimit(1).minimumScaleFactor(0.72)
        Text(detail).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.muted)
          .lineLimit(2).minimumScaleFactor(0.85)
      }.padding(.leading, 21).padding(.trailing, 142).padding(.bottom, 67)
    }.frame(height: 171)
  }
}
