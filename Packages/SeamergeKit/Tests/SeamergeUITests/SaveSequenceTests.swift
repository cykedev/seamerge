import Testing

@testable import SeamergeUI

/// What a window does about saving, one thing at a time: saves one after another, a question
/// only once they have ended, one question at a time, and no save while a question is open.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SaveSequenceTests {
  @Test func aSaveIsWritingUntilItAndTheSavesAfterItHaveEnded() async {
    let saves = SaveSequence()
    var order: [String] = []
    #expect(saves.state == .idle)

    let (held, letEnd) = AsyncStream.makeStream(of: Void.self)
    let (handedOver, sayHandedOver) = AsyncStream.makeStream(of: Void.self)

    let first = Task {
      await saves.run {
        for await _ in held { break }
        order.append("first")
        return true
      }
    }
    await untilWriting(saves)
    let second = Task {
      sayHandedOver.yield()
      return await saves.run {
        order.append("second")
        return false
      }
    }
    for await _ in handedOver { break }
    #expect(saves.state == .writing)
    letEnd.yield()

    #expect(await first.value)
    #expect(!(await second.value))
    #expect(order == ["first", "second"])
    #expect(saves.state == .idle)
  }

  @Test func aQuestionWaitsForTheSavesAndIsAskingUntilItIsAnswered() async {
    let saves = SaveSequence()
    var order: [String] = []
    let (held, letEnd) = AsyncStream.makeStream(of: Void.self)
    let saving = Task {
      await saves.run {
        for await _ in held { break }
        order.append("save")
        return true
      }
    }
    await untilWriting(saves)
    letEnd.yield()

    let answer = await saves.ask {
      order.append("question")
      #expect(saves.state == .asking)
      return 7
    }

    #expect(answer == 7)
    #expect(order == ["save", "question"])
    #expect(saves.state == .idle)
    _ = await saving.value
  }

  @Test func aSecondQuestionWhileOneIsOpenIsNotAsked() async {
    let saves = SaveSequence()
    var secondAnswer: Int? = 0
    var isSecondAsked = false

    await saves.ask {
      secondAnswer = await saves.ask {
        isSecondAsked = true
        return 2
      }
    }

    #expect(secondAnswer == nil)
    #expect(!isSecondAsked)
    #expect(saves.state == .idle)
  }

  @Test func noSaveBeginsWhileAQuestionIsOpen() async {
    let saves = SaveSequence()
    var isWritten = false

    let isSaved = await saves.ask {
      await saves.run {
        isWritten = true
        return true
      }
    }

    #expect(isSaved == false)
    #expect(!isWritten)
    #expect(saves.state == .idle)
  }

  @Test func waitingEndsOnceEverySaveHasEnded() async {
    let saves = SaveSequence()
    var hasEnded = false
    let (held, letEnd) = AsyncStream.makeStream(of: Void.self)
    let saving = Task {
      await saves.run {
        for await _ in held { break }
        hasEnded = true
        return true
      }
    }
    await untilWriting(saves)
    letEnd.yield()

    await saves.waitUntilDone()

    #expect(hasEnded)
    #expect(saves.state == .idle)
    _ = await saving.value
  }

  /// Yields until `saves` writes.
  ///
  /// A task that was just started begins when the scheduler gets to it, which a single yield
  /// does not promise. The save a test waits for here holds until the test lets it end, so the
  /// state cannot pass unseen; the time limit of the suite ends a wait that never does.
  private func untilWriting(_ saves: SaveSequence) async {
    while saves.state != .writing {
      await Task.yield()
    }
  }
}
