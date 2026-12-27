import AVFoundation
import AppKit
import SwiftUI

struct InputCard: View {
  let content: InputDisplay
  @Environment(\.colorScheme) private var scheme
  private var accent: Color {
    scheme == .dark
      ? Color(red: 0.45, green: 0.91, blue: 0.76) : Color(red: 0.03, green: 0.41, blue: 0.34)
  }

  var body: some View {
    Group {
      switch content {
      case .choices(let raw, let words, let page, let continuation):
        VStack(alignment: .leading, spacing: 7) {
          HStack {
            Text(raw).font(.system(.body, design: .monospaced)).lineLimit(1).truncationMode(.head)
            Spacer()
            Text("↑ ↓  第\(page+1)页").foregroundStyle(.secondary).font(.caption)
          }
          if words.isEmpty {
            Text("回车输入原文").foregroundStyle(.secondary)
          } else {
            HStack(spacing: 10) {
              Text("1").font(.system(.caption, design: .rounded, weight: .semibold))
              Text(words[0]).font(.system(size: 16, weight: .semibold)).lineLimit(2)
              Spacer(minLength: 0)
              Text("空格").font(.caption)
            }.foregroundStyle(accent)
              .padding(.vertical, 6).padding(.horizontal, 8)
              .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
            if words.count > 1 {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { alternatives(words) }.fixedSize(
                  horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 6) { alternatives(words) }
              }.padding(.horizontal, 8).padding(.top, 2)
            }
          }
          if let continuation {
            Divider()
            HStack(spacing: 7) {
              Image(systemName: "arrow.turn.down.right")
              Text(continuation).fontWeight(.medium)
              Spacer()
              Text("Tab 续写").font(.caption)
            }.foregroundStyle(accent)
          }
        }
      case .practice(let round):
        review(round)
      case .lesson(let item, let saved):
        let parts = item.segments(.en)
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 6) {
            Image(systemName: "text.bubble")
            Text(item.personal?.kind == .word ? "局部词义" : "言外 · 随手学")
            Spacer()
            if saved { Label("已收藏", systemImage: "bookmark.fill") }
          }.font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
          Text(highlight(parts)).font(.system(size: 18, weight: .medium, design: .rounded))
            .fixedSize(horizontal: false, vertical: true)
          if let reading = item.reading(.en) {
            Text(reading).foregroundStyle(.secondary).font(.system(size: 13))
          }
          Text(item.personal?.meaning ?? item.text(.zh)).font(.system(size: 13, weight: .medium))
          if let tip = item.personal?.usageTip {
            Text(tip).font(.callout).foregroundStyle(.secondary)
          }
          Divider()
          HStack {
            Text(item.personal?.kind == .word ? "⌃⇧L  听读" : "⌃⇧L  听整句")
            Spacer()
            Text(saved ? "⌃⇧R  复习" : "⌃⇧S  收藏")
            Spacer()
            Text("Esc  收起")
          }.font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        }
      case .status(let title): Text(title).foregroundStyle(accent)
      }
    }.padding(14).frame(width: 360, alignment: .leading)
      .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
      .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.primary.opacity(0.12)))
  }

  private func review(_ round: Practice) -> some View {
    let quiz = round.quiz
    let item = quiz.lesson
    let parts = item.segments(.en)
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Image(systemName: "rectangle.stack")
        Text("收藏复习   \(round.index+1) / \(round.count)")
        Spacer()
        if round.answered {
          Text(quiz.solved ? "答对了" : "再记一次")
        } else {
          Text(round.card.status)
        }
      }.font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
      Text(item.text(.zh)).font(.system(size: 14, weight: .medium))
        .fixedSize(horizontal: false, vertical: true)
      Text(highlight(round.answered ? parts : (parts.0, " ______ ", parts.2)))
        .font(.system(size: 18, weight: .medium, design: .rounded))
        .fixedSize(horizontal: false, vertical: true)
      if round.answered {
        if let mistake = quiz.mistake {
          Text("你选了 \(mistake.text) · \(mistake.meaning)")
            .font(.callout).foregroundStyle(.secondary)
        }
        if let reading = item.reading(.en) { Text(reading).foregroundStyle(.secondary) }
        Text(item.personal?.usageTip ?? item.teachingNote(.en)).font(.callout)
        if let due = round.nextDue {
          Text("下次复习 · " + due.formatted(.relative(presentation: .named)))
            .foregroundStyle(accent).font(.callout)
        }
      } else {
        VStack(alignment: .leading, spacing: 7) {
          ForEach(quiz.options.indices, id: \.self) { i in
            HStack(spacing: 9) {
              Text(String(i + 1)).font(.system(.caption, design: .rounded, weight: .bold))
                .frame(width: 21, height: 21).background(
                  accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 5)
                )
                .foregroundStyle(accent)
              Text(quiz.options[i].text).font(.system(size: 14, weight: .medium))
            }
          }
        }
      }
      Divider()
      HStack {
        Text("⌃⇧L  听读")
        Spacer()
        Text(round.last ? "⌃⇧R  结束" : "⌃⇧R  下一张")
        Spacer()
        Text("Esc  收起")
      }.font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private func alternatives(_ words: [String]) -> some View {
    ForEach(words.indices.dropFirst(), id: \.self) { index in
      HStack(spacing: 7) {
        Text(String(index + 1)).font(.system(.caption, design: .rounded)).foregroundStyle(
          .secondary)
        Text(words[index]).font(.system(size: 14)).lineLimit(2)
      }
    }
  }

  private func highlight(_ parts: (String, String, String)) -> AttributedString {
    var phrase = AttributedString(parts.1)
    phrase.backgroundColor = accent.opacity(0.15)
    phrase.foregroundColor = accent
    return AttributedString(parts.0) + phrase + AttributedString(parts.2)
  }
}

@MainActor
private final class FloatingPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

@MainActor
final class InputPanel: InputOutput {
  private var speech: AVSpeechSynthesizer?
  private let panel: NSPanel
  private let host = NSHostingView(rootView: InputCard(content: .status("")))

  private let orderFront: (NSPanel) -> Void
  init(orderFront: @escaping (NSPanel) -> Void = { $0.orderFrontRegardless() }) {
    self.orderFront = orderFront
    panel = FloatingPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [
      .moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle,
    ]
    panel.contentView = host
  }

  static func frame(for size: NSSize, caret: NSRect, screen: NSRect) -> NSRect {
    let safe = screen.insetBy(dx: 6, dy: 6)
    let x = min(max(safe.minX, caret.minX), safe.maxX - size.width)
    let below = caret.minY - size.height - 5
    let y = below < safe.minY ? caret.maxY + 5 : below
    return NSRect(
      origin: NSPoint(x: x, y: min(max(safe.minY, y), safe.maxY - size.height)), size: size)
  }

  @discardableResult func show(_ content: InputDisplay, at caret: NSRect, level: Int) -> Bool {
    guard caret.height > 0,
      let screen = NSScreen.screens.first(where: {
        $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
      })
    else {
      hide()
      return false
    }
    host.rootView = InputCard(content: content)
    host.layoutSubtreeIfNeeded()
    let frame = Self.frame(for: host.fittingSize, caret: caret, screen: screen.visibleFrame)
    panel.level = NSWindow.Level(rawValue: max(NSWindow.Level.floating.rawValue, level + 1))
    panel.setFrame(frame, display: true)
    if !panel.isVisible { orderFront(panel) }
    return true
  }

  func hide() { panel.orderOut(nil) }
  func stop() { speech?.stopSpeaking(at: .immediate) }

  func speak(_ english: String) {
    stop()
    guard let voice = AVSpeechSynthesisVoice(language: "en-US") else { return }
    if speech == nil { speech = AVSpeechSynthesizer() }
    let utterance = AVSpeechUtterance(string: english)
    utterance.voice = voice
    utterance.rate = 0.44
    speech?.speak(utterance)
  }
}
