import SwiftUI

struct WordBook: View {
  @Environment(\.appLook) private var look
  @Environment(\.scenePhase) private var scenePhase
  @State private var words = PersonalDictionary()
  @State private var edit: PersonalTerm?
  @State private var removal: PersonalTerm?
  @State private var message: String?
  @State private var search = ""
  var body: some View {
    let visible = words.search(search)
    return ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text("把常用的人名和地点加进来，下次打全拼或短码就能选。")
          .font(.subheadline).foregroundStyle(Color.muted)
        Button {
          edit = .suggested("")
        } label: {
          Label("添加词条", systemImage: "plus").pill(true)
        }
        if !words.entries.isEmpty {
          HStack {
            Image(systemName: "magnifyingglass")
            TextField("词条、拼音、短码或九宫格数字", text: $search).autocorrectionDisabled()
          }.padding(.horizontal, 16).frame(height: 46).background(Color.sheet, in: Capsule())
        }
        if let message { Text(message).foregroundStyle(.red) }
        if words.entries.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text("试试这样的写法").font(.subheadline).foregroundStyle(Color.muted)
            Text("星河书屋").font(.title.bold())
            Text("xingheshuwu  ·  xhsw  ·  9479").font(.body.monospaced())
          }.paperCard()
        } else if visible.isEmpty {
          Text("没有找到匹配的词条。")
        }
        LazyVStack(spacing: 12) {
          ForEach(visible) { item in
            HStack(spacing: 10) {
              Button {
                edit = item
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  Text(item.kind.rawValue).font(.caption.bold()).foregroundStyle(look.tint)
                  Text(item.text).font(.title3.bold())
                  Text(item.spelling).font(.subheadline.monospaced()).foregroundStyle(Color.muted)
                  if !item.shortcut.isEmpty {
                    Text(item.shortcut + "  ·  " + KeypadIndex.code(item.shortcut))
                      .font(.subheadline.bold().monospaced())
                  }
                }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                  .contentShape(Rectangle())
              }.buttonStyle(.plain)
              Button {
                removal = item
              } label: {
                Image(systemName: "trash").frame(width: 40, height: 44)
              }.accessibilityLabel("删除" + item.text)
            }.paperCard()
          }
        }
        Text(
          "已保存 \(words.entries.count) / \(PersonalDictionary.limit) 条。词库只保存在本机，主 App 和言外键盘共用。重新调出键盘即可载入。请勿添加密码等敏感内容。"
        )
        .font(.footnote).foregroundStyle(Color.muted)
      }.padding(20)
    }.clipped().background(Mist()).navigationTitle("个人词库").navigationBarTitleDisplayMode(.inline)
      .onAppear { reload() }
      .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
      .sheet(item: $edit, onDismiss: reload) { entry in WordEditor(initial: entry, words: words) }
      .confirmationDialog(
        "删除这个词条？", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
        presenting: removal
      ) { entry in
        Button("删除「\(entry.text)」", role: .destructive) {
          do { words = try DictionaryVault.edit { $0.remove(entry.id) } } catch {
            message = error.localizedDescription
          }
        }
      }
  }

  private func reload() {
    do {
      words = try DictionaryVault.load()
      message = nil
    } catch { message = error.localizedDescription }
  }
}

private struct WordEditor: View {
  let initial: PersonalTerm
  let words: PersonalDictionary
  @State private var text: String
  @State private var reading: String
  @State private var shortcut: String
  @State private var kind: PersonalTerm.Kind
  @State private var errorText: String?
  @Environment(\.dismiss) private var dismiss

  init(initial: PersonalTerm, words: PersonalDictionary) {
    self.words = words
    self.initial = initial
    _text = State(initialValue: initial.text)
    _reading = State(initialValue: initial.spelling)
    _shortcut = State(initialValue: initial.shortcut)
    _kind = State(initialValue: initial.kind)
  }

  var body: some View {
    let entry = PersonalTerm(
      id: initial.id, text: text, spelling: reading, shortcut: shortcut, kind: kind)
    NavigationStack {
      Form {
        Section {
          Picker("类型", selection: $kind) {
            ForEach(PersonalTerm.Kind.allCases, id: \.self) { Text($0.rawValue) }
          }.pickerStyle(.segmented)
          TextField("输入词条，例如星河书屋", text: $text).onChange(of: text) { old, value in
            let previous = PersonalTerm.suggested(old)
            let generated = PersonalTerm.suggested(value)
            if reading.isEmpty || reading == previous.spelling { reading = generated.spelling }
            if shortcut.isEmpty || shortcut == previous.shortcut { shortcut = generated.shortcut }
          }
        } footer: {
          Text("2 至 24 个字，可包含字母、空格或连字符。")
        }
        Section {
          LabeledContent("全拼") {
            TextField("xingheshuwu", text: $reading).multilineTextAlignment(.trailing)
          }
          LabeledContent("短码") {
            TextField("可选", text: $shortcut).multilineTextAlignment(.trailing)
          }
          if entry.valid {
            LabeledContent("九宫格全拼", value: KeypadIndex.code(entry.spelling))
            if !entry.shortcut.isEmpty {
              LabeledContent("九宫格短码", value: KeypadIndex.code(entry.shortcut))
              let conflicts = words.conflicts(with: entry)
              if !conflicts.isEmpty {
                Text("与「" + conflicts.prefix(3).joined(separator: "」「") + "」同码。可以保留，或换一个短码。").font(
                  .footnote
                ).foregroundStyle(.secondary)
              }
            }
          }
        } footer: {
          Text("自动生成的读音可以修改，ü 用 v 代替。短码可填 2 至 12 个字母。")
        }
        if let errorText { Text(errorText).foregroundStyle(.red) }
      }.textInputAutocapitalization(.never).autocorrectionDisabled()
        .navigationTitle(initial.text.isEmpty ? "添加词条" : "编辑词条").navigationBarTitleDisplayMode(
          .inline
        )
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("保存") {
              do {
                _ = try DictionaryVault.edit { book in
                  if !initial.text.isEmpty && !book.entries.contains(initial) {
                    throw PersonalDictionary.Failure.changed
                  }
                  try book.save(entry)
                }
                dismiss()
              } catch { errorText = error.localizedDescription }
            }.disabled(text.isEmpty)
          }
        }
    }
  }
}
