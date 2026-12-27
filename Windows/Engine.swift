import Foundation

// Each TSF instance owns one thread-confined engine. No Bundle.main (the
// foreground application), preferences, network or host document are used.
private final class DesktopEngine {
  let graph: Conversation
  let dictionary: Pinyin
  let index = KeypadIndex(data: Data())  // Full alphabet input only.
  var decoder = SentenceDecoder()
  var results = [String]()
  var pattern: EnglishPattern?

  init(folder: String) throws {
    let root = URL(fileURLWithPath: folder, isDirectory: true)
    func read(_ file: String) throws -> String {
      // Windows checkouts can contain CRLF; the pinyin offsets assume LF.
      try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
        .replacingOccurrences(of: "\r\n", with: "\n")
    }
    dictionary = Pinyin(tsv: try read("Pinyin.tsv"))
    let extended = try Data(
      contentsOf: root.appendingPathComponent("Extended.tsv"), options: .mappedIfSafe)
    graph = Conversation(tsv: try read("Context.tsv"), extended: ExtendedLexicon(data: extended))
    guard !dictionary.spellings.isEmpty, !graph.readings.isEmpty else {
      throw CocoaError(.fileReadCorruptFile)
    }
  }

  func candidates(_ raw: String, after context: String) {
    results.removeAll(keepingCapacity: true)
    guard !raw.isEmpty, raw.utf8.count <= Pinyin.maxInput,
      raw.utf8.allSatisfy({ (97...122).contains($0) })
    else { return }
    let paths = decoder.paths(
      input: raw, context: context, model: graph, dictionary: dictionary, index: index)
    func add(_ text: String) {
      guard results.count < 5, text.allSatisfy(MixedInput.isHan), !text.isEmpty,
        !results.contains(text)
      else { return }
      results.append(text)
    }
    // Never commit a partial prefix as if it consumed all the typed keys.
    for path in paths where path.consumed == raw.count { add(path.text) }
    for entry in dictionary.candidates(raw, decoded: results.first)
    where entry.consumed == raw.count {
      add(entry.text)
    }
  }

  func clear() {
    decoder = SentenceDecoder()
    results.removeAll()
    pattern = nil
  }
}

private func engine(_ handle: UnsafeMutableRawPointer) -> DesktopEngine {
  Unmanaged<DesktopEngine>.fromOpaque(handle).takeUnretainedValue()
}

@_cdecl("yw_create")
public func createEngine(_ path: UnsafePointer<UInt16>, _ count: Int32) -> UnsafeMutableRawPointer?
{
  guard (1...32767).contains(count),
    let value = try? DesktopEngine(
      folder: String(decoding: UnsafeBufferPointer(start: path, count: Int(count)), as: UTF16.self))
  else { return nil }
  return Unmanaged.passRetained(value).toOpaque()
}

@_cdecl("yw_destroy")
public func destroyEngine(_ handle: UnsafeMutableRawPointer) {
  Unmanaged<DesktopEngine>.fromOpaque(handle).release()
}

@_cdecl("yw_clear")
public func clearEngine(_ handle: UnsafeMutableRawPointer) { engine(handle).clear() }

@_cdecl("yw_lookup")
public func lookup(
  _ handle: UnsafeMutableRawPointer, _ keys: UnsafePointer<UInt8>, _ length: Int32,
  _ prior: UnsafePointer<UInt16>, _ count: Int32
) -> Int32 {
  let instance = engine(handle)
  guard (1...160).contains(length), (0...80).contains(count) else {
    instance.clear()
    return 0
  }
  let raw = String(decoding: UnsafeBufferPointer(start: keys, count: Int(length)), as: UTF8.self)
  let context = String(
    decoding: UnsafeBufferPointer(start: prior, count: Int(count)), as: UTF16.self)
  instance.pattern = nil
  instance.candidates(raw, after: context)
  return Int32(instance.results.count)
}

// Return -1 to suppress lessons for the remainder of this editing context.
@_cdecl("yw_teach")
public func teach(_ handle: UnsafeMutableRawPointer, _ input: UnsafePointer<UInt16>, _ count: Int32)
  -> Int32
{
  let instance = engine(handle)
  instance.clear()
  guard (1...80).contains(count) else { return -1 }
  let text = String(decoding: UnsafeBufferPointer(start: input, count: Int(count)), as: UTF16.self)
  guard !LearningRequest.containsSensitiveTerm(text) else { return -1 }
  guard let request = LearningRequest(text, from: .zh, to: .en).activeLocalSentence() else {
    return 0
  }
  instance.pattern = EnglishPattern.match(request)
  return instance.pattern == nil ? 0 : 1
}

// No borrowed buffers cross the boundary. Lengths are UTF-16 code units.
@_cdecl("yw_copy")
public func copyResult(
  _ handle: UnsafeMutableRawPointer, _ slot: Int32,
  _ output: UnsafeMutablePointer<UInt16>, _ capacity: Int32
) -> Int32 {
  let instance = engine(handle)
  let value: String?
  switch slot {
  case -1: value = instance.pattern?.sentence
  case -2: value = instance.pattern?.focus
  case -3: value = instance.pattern?.meaning
  default: value = instance.results.indices.contains(Int(slot)) ? instance.results[Int(slot)] : nil
  }
  guard let value, value.utf16.count <= capacity else { return 0 }
  for (i, unit) in value.utf16.enumerated() { output[i] = unit }
  return Int32(value.utf16.count)
}
