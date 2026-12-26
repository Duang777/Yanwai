import SwiftUI

struct PracticeButton: View {
  let store: StudyStore
  let lesson: Lesson
  @State private var practicing = false

  var body: some View {
    Button {
      practicing = true
    } label: {
      Text("练一句").pill(true)
    }
    .sheet(isPresented: $practicing) {
      Practice(store: store, items: [Card(lesson, from: store.source, to: store.target)])
    }
  }
}

struct Notebook: View {
  let store: StudyStore
  @State private var queue = [Card]()
  @State private var practicing = false
  @State private var query = ""

  private var visible: [Card] {
    store.cards.filter {
      query.isEmpty || ($0.lesson?.text($0.from).localizedCaseInsensitiveContains(query) ?? false)
        || ($0.lesson?.text($0.to).localizedCaseInsensitiveContains(query) ?? false)
    }
  }

  var body: some View {
    NavigationStack {
      List {
        if store.cards.isEmpty {
          ContentUnavailableView(
            "从一句话开始", systemImage: "bookmark",
            description: Text("在「学一句」收藏喜欢的表达，回来遮住重点，试着自己说一遍。")
          )
          .listRowBackground(Color.clear)
        } else {
          Section {
            TimelineView(.periodic(from: .now, by: 60)) { time in
              let due = visible.filter { $0.due <= time.date }
              Button {
                queue = due.isEmpty ? visible : due
                practicing = true
              } label: {
                Text(due.isEmpty ? "自由练习" : "复习 \(due.count) 句").pill(true)
              }.disabled(visible.isEmpty)
            }
          }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
          Section("已收藏 · \(visible.count)") {
            ForEach(visible) { card in
              if let lesson = card.lesson {
                Button {
                  queue = [card]
                  practicing = true
                } label: {
                  VStack(alignment: .leading, spacing: 8) {
                    Text(lesson.text(card.from) + " · " + lesson.intent).font(.subheadline)
                    Phrase(lesson: lesson, lang: card.to).font(.title3)
                    if card.due > Date() {
                      Text("下次复习 " + card.due.formatted(.relative(presentation: .named)))
                        .font(.caption).foregroundStyle(Color.muted)
                    }
                  }.padding(.vertical, 6)
                }.swipeActions { Button("移除", role: .destructive) { store.remove(card) } }
              }
            }
          }.listRowBackground(Color.sheet)
        }
        Text("这里只显示在主 App 收藏的表达。系统键盘的收藏保存在键盘内。")
          .font(.footnote).foregroundStyle(Color.muted).listRowBackground(Color.clear)
      }
      .scrollContentBackground(.hidden).background(Color.paper)
      .navigationTitle("表达本").searchable(text: $query, prompt: "搜索原句或译文")
      .sheet(isPresented: $practicing) { Practice(store: store, items: queue) }
    }
  }
}

struct Practice: View {
  let store: StudyStore
  let items: [Card]
  @State private var index = 0
  @State private var shown = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        if items.indices.contains(index), let original = items[index].lesson {
          let card = items[index]
          let lesson =
            original.id == "bill" && card.from == .zh
            ? Lesson.all.first { $0.id == "coffee" } ?? original : original
          VStack(alignment: .leading, spacing: 22) {
            Text("\(index + 1) / \(items.count)   ·   \(lesson.intent)").foregroundStyle(
              Color.muted)
            Text(lesson.text(card.from)).font(.title2.weight(.medium))
            Phrase(lesson: lesson, lang: card.to, hidden: !shown).font(.largeTitle)
            if shown {
              Text(lesson.note).foregroundStyle(Color.muted)
              HStack {
                Button {
                  next(card, recalled: false)
                } label: {
                  Text("再练一次").pill()
                }
                Button {
                  next(card, recalled: true)
                } label: {
                  Text("想起来了").pill(true)
                }
              }
            } else {
              Button {
                shown = true
              } label: {
                Text("看答案").pill(true)
              }
            }
          }.paperCard().padding(20)
          if !store.cards.contains(where: { $0.id == card.id }) {
            Text("收藏原句后，会为你安排后续复习。").font(.footnote).foregroundStyle(Color.muted)
          }
        }
      }.background(Color.paper)
        .navigationTitle("试着说出来").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() } }
    }
  }

  private func next(_ card: Card, recalled: Bool) {
    store.review(card, recalled: recalled)
    shown = false
    if !recalled { return }
    if index + 1 < items.count { index += 1 } else { dismiss() }
  }
}
