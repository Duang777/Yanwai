import Foundation

func loadConversation(_ tsv: String) throws -> Conversation {
  #if BASELINE_LEXICON
    return Conversation(tsv: tsv)
  #else
    let data = try Data(
      contentsOf: URL(fileURLWithPath: "Keyboard/Extended.tsv"), options: .mappedIfSafe)
    return Conversation(tsv: tsv, extended: ExtendedLexicon(data: data))
  #endif
}
