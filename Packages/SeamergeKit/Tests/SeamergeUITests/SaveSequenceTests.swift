import Testing

@testable import SeamergeUI

/// Saves one after another: none begins while another runs, each in the order it was handed
/// over, and waiting for them ends once every one has ended.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SaveSequenceTests {
  @Test func savesRunOneAfterAnotherInTheOrderTheyWereHandedOver() async {
    let saves = SaveSequence()
    var running = 0
    var mostRunning = 0
    var ended: [Int] = []
    // Each save lets go of the main actor halfway, where a save running beside it would begin.
    let tasks = (1...3).map { number in
      Task {
        await saves.run {
          running += 1
          mostRunning = max(mostRunning, running)
          await Task.yield()
          running -= 1
          ended.append(number)
          return true
        }
      }
    }

    var saved: [Bool] = []
    for task in tasks {
      saved.append(await task.value)
    }

    #expect(saved == [true, true, true])
    #expect(mostRunning == 1)
    #expect(ended == [1, 2, 3])
    #expect(!saves.isUnderWay)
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
    #expect(saves.isUnderWay)

    await saves.waitUntilDone()

    #expect(hasEnded)
    #expect(!saves.isUnderWay)
    _ = await saving.value
  }
}
