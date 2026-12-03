import Testing

@testable import ScoreCardData

private actor Log {
  var changes: [Bool] = []
  var reconnects = 0
  func change(_ online: Bool) { changes.append(online) }
  func reconnect() { reconnects += 1 }
}

struct ConnectivityTests {
  @Test func startsOnlineAndFirstOnlineUpdateIsNotAReconnect() {
    var tracker = ConnectivityTracker()
    #expect(tracker.isOnline)
    #expect(tracker.update(true) == false)
  }

  @Test func onlyOfflineToOnlineIsAReconnect() {
    var tracker = ConnectivityTracker()
    #expect(tracker.update(false) == false)
    #expect(!tracker.isOnline)
    #expect(tracker.update(false) == false)
    #expect(tracker.update(true) == true)
    #expect(tracker.isOnline)
    #expect(tracker.update(true) == false)
  }

  @Test func watchRefreshesOncePerReconnect() async {
    let log = Log()
    let (stream, continuation) = AsyncStream.makeStream(of: Bool.self)
    for value in [true, false, false, true, true, false, true] { continuation.yield(value) }
    continuation.finish()
    await ConnectivityTracker.watch(
      stream, onChange: { await log.change($0) }, onReconnect: { await log.reconnect() })
    #expect(await log.reconnects == 2)
    #expect(await log.changes == [false, true, false, true])
  }

  @Test func startingOfflineThenOnlineRefreshes() async {
    let log = Log()
    let (stream, continuation) = AsyncStream.makeStream(of: Bool.self)
    continuation.yield(false)
    continuation.yield(true)
    continuation.finish()
    await ConnectivityTracker.watch(stream, onReconnect: { await log.reconnect() })
    #expect(await log.reconnects == 1)
  }
}
