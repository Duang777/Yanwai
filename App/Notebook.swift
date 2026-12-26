import SwiftUI

struct PracticeButton: View {
  let store: StudyStore
  let lesson: Lesson
  @State private var round: PracticeRound?
  var body: some View {
    Button {
      let card = store.existing(lesson) ?? Card(lesson, from: store.source, to: store.target)
      round = PracticeRound(cards: [card], mode: .choice)
    } label: {
      Label(
        lesson.personal?.kind == .word ? "练习这个词" : "练习这句", systemImage: "pencil.and.list.clipboard"
      ).pill(true)
    }
    .sheet(item: $round) { Practice(store: store, round: $0) }
  }
}

struct Notebook: View {
  private enum Filter: String, CaseIterable {
    case all = "全部"
    case due = "到期"
    case weak = "待巩固"
  }
  let store: StudyStore
  @Environment(\.appLook) private var look
  @State private var round: PracticeRound?
  @State private var query = ""
  @State private var filter = Filter.all
  @AppStorage("practiceMode") private var mode = PracticeMode.adaptive
  @State private var removal: Card?
  @State private var choosing: Card?
  @State private var coaching: Card?
  @State private var message: String?

  private var subtitle: String {
    if store.cards.isEmpty { return "留住想再说一遍的话。" }
    let today = store.cards.filter { card in
      guard let last = card.history?.lastDate else { return false }
      return Calendar.current.isDateInToday(last)
    }.count
    return "已收藏 \(store.cards.count) 条表达  ·  今天练过 \(today) 条"
  }

  private var visible: [Card] {
    store.cards.filter {
      query.isEmpty || ($0.lesson?.text($0.from).localizedCaseInsensitiveContains(query) ?? false)
        || ($0.lesson?.text($0.to).localizedCaseInsensitiveContains(query) ?? false)
    }
  }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 15) {
        Masthead(
          title: "我的表达本",
          detail: subtitle)
        if store.cards.isEmpty {
          ContentUnavailableView(
            "从一句话开始", systemImage: "books.vertical",
            description: Text("在「学一句」收藏，或在键盘收藏时勾选「同时加入表达本」。"))
        } else {
          HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField("搜索原句或译文", text: $query).autocorrectionDisabled()
            if !query.isEmpty {
              Button {
                query = ""
              } label: {
                Image(systemName: "xmark.circle.fill")
              }
            }
          }.padding(.horizontal, 18).frame(height: 48).background(Color.sheet, in: Capsule())
          TimelineView(.periodic(from: .now, by: 60)) { time in
            collection(at: time.date)
          }
        }
        Label("键盘收藏时勾选「同时加入表达本」，就能在这里复习。", systemImage: "keyboard")
          .font(.footnote).foregroundStyle(Color.muted).padding(.vertical, 8)
      }.padding(.horizontal, 18).padding(.bottom, 36)
    }.clipped().background(Mist()).scrollDismissesKeyboard(.interactively)
      .onAppear { NotebookInbox.receive(into: store) }
      .sheet(item: $round) { Practice(store: store, round: $0) }
      .sheet(item: $coaching) { card in
        if let lesson = card.lesson {
          let input = LearningRequest(lesson.text(card.from), from: card.from, to: card.to)
          Coach(
            request: TutorRequest(
              input: input, practiceFocus: lesson.segments(card.to).1,
              depth: store.coachingDepth(for: input, card: card)),
            store: store, original: card)
        }
      }
      .sheet(item: $choosing) { card in
        if let item = card.lesson {
          FocusPicker(
            item, from: card.from, to: card.to, actionTitle: "另存为新卡", cancel: { choosing = nil }
          ) { updated in
            let added = store.addCopy(Card(updated, from: card.from, to: card.to))
            choosing = nil
            message = added ? "已保存新重点，原卡进度保持不变。" : "这个重点已在表达本里。"
          }.presentationDetents([.medium, .large])
        }
      }
      .alert(
        "表达本", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
      ) {
        Button("好") { message = nil }
      } message: {
        Text(message ?? "")
      }
      .confirmationDialog(
        "管理收藏", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
        presenting: removal
      ) { card in
        if let lesson = card.lesson, lesson.segments(card.to).1.count <= 80 {
          Button(card.needsWork ? "AI 私教 · 针对错题练" : "AI 私教 · 换个场景练") { coaching = card }
        }
        if card.lesson?.allowsSelection(in: card.to) == true {
          Button("另选重点") { choosing = card }
        }
        Button("移除收藏", role: .destructive) { store.remove(card) }
      }
  }

  private func collection(at now: Date) -> some View {
    let ordered = Card.prioritized(visible, at: now)
    let due = ordered.filter { $0.shouldPrompt(at: now) }
    let weak = ordered.filter(\.needsWork)
    let listed = filter == .all ? ordered : filter == .weak ? weak : due
    let queue = filter == .all && !due.isEmpty ? due : listed
    return LazyVStack(alignment: .leading, spacing: 14) {
      HStack {
        category(.all, ordered.count)
        category(.due, due.count)
        category(.weak, weak.count)
      }
      if listed.isEmpty {
        Text(!query.isEmpty ? "没有匹配的表达" : filter == .due ? "暂时没有到期的表达。" : "没有需要巩固的表达。")
          .font(.callout).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 90)
      } else {
        VStack(spacing: 12) {
          Picker("练习模式", selection: $mode) {
            ForEach(PracticeMode.allCases) { kind in Text(kind.rawValue).tag(kind) }
          }.pickerStyle(.segmented)
          if mode == .adaptive {
            Text("根据每条表达的复习记录选题，每轮最多 5 条。")
              .font(.footnote).foregroundStyle(Color.muted)
          }
          let batch = mode == .adaptive ? Array(queue.prefix(PracticeRound.adaptiveLimit)) : queue
          Button {
            round = PracticeRound(cards: batch, mode: mode)
          } label: {
            Label(
              "\(filter == .weak ? "巩固" : due.isEmpty ? "自由练习" : "复习到期") \(batch.count) 条",
              systemImage: mode == .listening ? "headphones" : "play.fill"
            ).pill(true)
          }
        }.paperCard()
        ForEach(listed) { card in
          if let lesson = card.lesson {
            VStack(alignment: .leading, spacing: 6) {
              HStack {
                Text(card.from.name + " → " + card.to.name).font(.caption.bold())
                Spacer()
                Text(card.status).font(.caption.weight(.medium)).foregroundStyle(look.tint)
                Button {
                  removal = card
                } label: {
                  Image(systemName: "ellipsis").frame(width: 38, height: 32)
                }
                .accessibilityLabel("管理收藏")
              }
              Button {
                round = PracticeRound(cards: [card], mode: mode)
              } label: {
                VStack(alignment: .leading, spacing: 8) {
                  Text(lesson.text(card.from)).font(.subheadline.weight(.medium)).foregroundStyle(
                    Color.muted)
                  if mode == .adaptive {
                    Label("建议" + card.suggestedMode.rawValue, systemImage: "graduationcap")
                      .font(.subheadline.weight(.semibold))
                  } else if mode == .assembly {
                    Label(
                      lesson.allowsSelection(in: card.to) ? "拼句练习" : "重点拼写",
                      systemImage: "rectangle.split.3x1"
                    ).font(
                      .subheadline.weight(.semibold))
                  } else if mode == .listening {
                    Label("听写整句", systemImage: "headphones").font(.subheadline.weight(.semibold))
                  } else {
                    Phrase(
                      lesson: lesson, lang: card.to, hidden: mode == .spelling,
                      marker: look.highlight
                    ).font(.title3.bold())
                  }
                  if let log = card.history {
                    Text(
                      "独立答对 \(log.correct) 次   ·   答错 \(log.missed) 次   ·   看答案 \(log.revealed) 次"
                    ).font(.caption)
                  }
                  if card.due > now {
                    Text("下次复习 " + card.due.formatted(.relative(presentation: .named)))
                      .font(.caption).foregroundStyle(Color.muted)
                  }
                }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                  .contentShape(Rectangle())
              }.buttonStyle(.plain)
            }.paperCard()
          }
        }
      }
    }
  }

  private func category(_ item: Filter, _ count: Int) -> some View {
    Button {
      filter = item
    } label: {
      Text("\(item.rawValue) \(count)").font(.subheadline.weight(.semibold)).lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 42)
        .foregroundStyle(filter == item ? look.foreground : Color.ink)
        .background(filter == item ? look.tint : Color.sheet, in: Capsule())
    }.accessibilityAddTraits(filter == item ? .isSelected : [])
  }
}
