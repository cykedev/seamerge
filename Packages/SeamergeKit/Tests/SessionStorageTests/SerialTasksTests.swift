import Testing

@testable import SessionStorage

/// Tasks one after another: none begins while another runs, each in the order it was handed
/// over, and waiting for them ends once every one has ended.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SerialTasksTests {
  @Test func tasksRunOneAfterAnotherInTheOrderTheyWereHandedOver() async {
    let tasks = SerialTasks<Int>()
    var running = 0
    var mostRunning = 0
    var ended: [Int] = []
    // Each task lets go of the main actor halfway, where a task running beside it would begin.
    let handedOver = (1...3).map { number in
      tasks.run {
        running += 1
        mostRunning = max(mostRunning, running)
        await Task.yield()
        running -= 1
        ended.append(number)
        return number
      }
    }

    var outcomes: [Int] = []
    for task in handedOver {
      outcomes.append(await task.value)
    }

    #expect(outcomes == [1, 2, 3])
    #expect(mostRunning == 1)
    #expect(ended == [1, 2, 3])
    #expect(!tasks.isUnderWay)
  }

  @Test func theLastTaskIsKnownUntilItHasEnded() async {
    let tasks = SerialTasks<Void>()
    #expect(tasks.last == nil)

    // The second task runs until the test lets it end, so that it is still under way once the
    // first has ended.
    let (end, letEnd) = AsyncStream.makeStream(of: Void.self)
    let first = tasks.run { await Task.yield() }
    let second = tasks.run {
      for await _ in end { break }
    }
    #expect(tasks.last == second)

    await first.value
    #expect(tasks.isUnderWay)
    #expect(tasks.last == second)
    letEnd.yield()
    await second.value
    #expect(tasks.last == nil)
  }

  @Test func waitingEndsOnceEveryTaskHasEnded() async {
    let tasks = SerialTasks<Void>()
    var endedCount = 0
    tasks.run {
      await Task.yield()
      // A task handed over while another runs is waited for as well.
      tasks.run {
        await Task.yield()
        endedCount += 1
      }
      endedCount += 1
    }
    #expect(tasks.isUnderWay)

    await tasks.waitUntilDone()

    #expect(endedCount == 2)
    #expect(!tasks.isUnderWay)
  }
}
