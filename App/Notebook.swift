import SwiftUI

private struct Round: Identifiable {
  let id = UUID()
  let cards: [Card]
}

struct PracticeButton: View {
  let store: StudyStore
  let lesson: Lesson
  @State private var round: Round?

  var body: some View {
    Button {
      let card = store.existing(lesson) ?? Card(lesson, from: store.source, to: store.target)
      round = Round(cards: [card])
    } label: {
      Label(
        lesson.personal?.kind == .word ? "练习这个词" : "练习这句", systemImage: "pencil.and.list.clipboard"
      ).pill(true)
    }
    .sheet(item: $round) { Practice(store: store, items: $0.cards) }
  }
}

struct Notebook: View {
  let store: StudyStore
  @State private var round: Round?
  @State private var query = ""
  @State private var removal: Card?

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
          detail: store.cards.isEmpty ? "留住想再说一遍的话。" : "收藏了 \(store.cards.count) 条表达"
        )
        .padding(.horizontal, -18).padding(.bottom, -32)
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
        }.padding(.horizontal, 18).frame(height: 52).background(Color.sheet, in: Capsule())
        if visible.isEmpty {
          ContentUnavailableView(
            store.cards.isEmpty ? "从一句话开始" : "没有匹配的表达", systemImage: "books.vertical",
            description: Text(store.cards.isEmpty ? "在「学一句」收藏词对或句对，回来练习。" : "换一个词搜索试试。"))
        } else {
          TimelineView(.periodic(from: .now, by: 60)) { time in
            let due = visible.filter { $0.due <= time.date }
            Button {
              round = Round(cards: due.isEmpty ? visible : due)
            } label: {
              Label(due.isEmpty ? "自由练习" : "复习 \(due.count) 条", systemImage: "play.fill").pill(true)
            }
          }
          ForEach(visible) { card in
            if let lesson = card.lesson {
              VStack(alignment: .leading, spacing: 8) {
                HStack {
                  Text(card.from.name + " → " + card.to.name).font(.caption.bold()).foregroundStyle(
                    Color.deep)
                  Spacer()
                  Button {
                    removal = card
                  } label: {
                    Image(systemName: "ellipsis").frame(width: 42, height: 32)
                  }
                  .accessibilityLabel("管理收藏")
                }
                Button {
                  round = Round(cards: [card])
                } label: {
                  VStack(alignment: .leading, spacing: 8) {
                    Text(lesson.text(card.from)).font(.subheadline.weight(.medium)).foregroundStyle(
                      Color.muted)
                    Phrase(lesson: lesson, lang: card.to).font(.title3.bold())
                    if card.due > Date() {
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
        Text("在其他 App 收藏的内容，请从言外键盘的学习设置中查看。")
          .font(.footnote).foregroundStyle(Color.muted).padding(.vertical, 8)
      }.padding(.horizontal, 18).padding(.bottom, 32)
    }.background(
      LinearGradient(
        colors: [Color.sky, Color.paper, Color.paper], startPoint: .top, endPoint: .bottom
      ).ignoresSafeArea()
    ).scrollDismissesKeyboard(.interactively)
      .sheet(item: $round) { Practice(store: store, items: $0.cards) }
      .confirmationDialog(
        "管理收藏", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
        presenting: removal
      ) { card in
        Button("移除收藏", role: .destructive) { store.remove(card) }
      }
  }
}

struct Practice: View {
  let store: StudyStore
  let items: [Card]
  @State private var index = 0
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        if items.indices.contains(index), let lesson = items[index].lesson {
          VStack(alignment: .leading, spacing: 24) {
            ProgressView(value: Double(index + 1), total: Double(items.count)).tint(Color.deep)
            Exercise(
              store: store, card: items[index], lesson: lesson, isLast: index + 1 == items.count
            ) {
              if index + 1 < items.count { index += 1 } else { dismiss() }
            }.id(index)
          }.padding(20)
        }
      }.background(Color.paper).navigationTitle("练一练 · \(index+1) / \(items.count)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("关闭") { dismiss() } }
    }
  }
}

private struct Exercise: View {
  let store: StudyStore
  let card: Card
  let isLast: Bool
  let next: () -> Void
  @State private var quiz: RecallQuiz

  init(store: StudyStore, card: Card, lesson: Lesson, isLast: Bool, next: @escaping () -> Void) {
    self.store = store
    self.card = card
    self.next = next
    self.isLast = isLast
    _quiz = State(initialValue: RecallQuiz(lesson, from: card.from, to: card.to))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(quiz.solved ? (quiz.revealed ? "参考答案" : "答对了") : "先自己说一遍").font(.title2.bold())
        Spacer()
        Finch().frame(width: 72, height: 72)
      }
      VStack(alignment: .leading, spacing: 16) {
        Text(quiz.lesson.text(card.from)).font(.title3.weight(.semibold))
        Phrase(lesson: quiz.lesson, lang: card.to, hidden: !quiz.solved).font(.title.bold())
        if quiz.solved { PronunciationGuide(lesson: quiz.lesson, language: card.to) }
      }.paperCard()
      if quiz.solved {
        Button(action: next) { Text(isLast ? "完成练习" : "下一句").pill(true) }
      } else {
        if let mistake = quiz.mistake {
          Text("这个选项来自「\(mistake.meaning)」，再试试。").foregroundStyle(Color.muted)
        }
        ForEach(quiz.options) { option in
          Button {
            quiz.choose(option)
          } label: {
            Text(option.text).font(.headline).padding(.horizontal, 8)
              .frame(maxWidth: .infinity, minHeight: 52)
              .background(
                quiz.mistake?.id == option.id ? Color.butter : Color.sheet,
                in: RoundedRectangle(cornerRadius: 18))
          }
        }
        Button("看答案") { quiz.reveal() }.frame(maxWidth: .infinity, minHeight: 44)
      }
    }.onChange(of: quiz.solved) { _, solved in
      if solved { store.review(card, recalled: !quiz.revealed && !quiz.hadMistake) }
    }
  }
}
