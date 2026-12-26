import Testing

@testable import YanwaiCore

struct PronunciationTests {
  @Test func allLessonsHaveFourReadingsAndSpeechLocales() throws {
    #expect(Set(Language.allCases.map(\.speechLocale)).count == 4)
    for lesson in Lesson.all {
      for language in Language.allCases {
        let reading = try #require(lesson.reading(language))
        #expect(!reading.isEmpty && !reading.contains("_"))
        #expect(!lesson.teachingNote(language).isEmpty)
        if language == .en { #expect(reading.first == "/" && reading.last == "/") }
        if language == .ja {
          #expect(
            reading.unicodeScalars.allSatisfy {
              (0x3040...0x30ff).contains($0.value) || $0.value == 32
            })
        }
      }
    }
  }

  @Test func everyDirectionHasOneCorrectChoiceAndAllowsRetry() throws {
    for lesson in Lesson.all {
      for source in [Language.zh, .en] {
        for target in Language.allCases where source != target {
          var quiz = RecallQuiz(lesson, from: source, to: target)
          #expect(quiz.options.count == 3)
          #expect(Set(quiz.options.map(\.id)).count == 3)
          let correct = try #require(quiz.options.first { $0.text == quiz.answer })
          let incorrect = try #require(quiz.options.first { $0.text != quiz.answer })
          quiz.choose(incorrect)
          #expect(quiz.mistake?.id == incorrect.id && !quiz.solved)
          quiz.choose(correct)
          #expect(quiz.mistake == nil && quiz.solved && !quiz.revealed)
          quiz.reveal()
          #expect(!quiz.revealed)
          #expect(quiz.lesson.text(target).contains(quiz.answer))
        }
      }
    }
  }

  @Test func transferAndRevealDifferFromRecall() throws {
    let bill = try #require(Lesson.find("我来吧", from: .zh).first)
    var quiz = RecallQuiz(bill, from: .zh, to: .en)
    #expect(quiz.lesson.text(.zh) == "咖啡我请")
    #expect(quiz.lesson.text(.en, hidden: true) == "Coffee’s ____.")
    #expect(quiz.answer == "on me")
    quiz.reveal()
    #expect(quiz.revealed && quiz.solved)
    #expect(bill.text(.zh) == "我来吧")
  }
}
