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

    let first = Task {
      await saves.run {
        await Task.yield()
        order.append("first")
        return true
      }
    }
    let second = Task {
      await saves.run {
        order.append("second")
        return false
      }
    }
    await Task.yield()
    #expect(saves.state == .writing)

    #expect(await first.value)
    #expect(!(await second.value))
    #expect(order == ["first", "second"])
    #expect(saves.state == .idle)
  }

  @Test func aQuestionWaitsForTheSavesAndIsAskingUntilItIsAnswered() async {
    let saves = SaveSequence()
    var order: [String] = []
    let saving = Task {
      await saves.run {
        await Task.yield()
        order.append("save")
        return true
      }
    }
    await Task.yield()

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
    let saving = Task {
      await saves.run {
        await Task.yield()
        hasEnded = true
        return true
      }
    }
    await Task.yield()
    #expect(saves.state == .writing)

    await saves.waitUntilDone()

    #expect(hasEnded)
    #expect(saves.state == .idle)
    _ = await saving.value
  }
}
