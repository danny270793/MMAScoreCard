import Foundation
import ScoreCardCore
import Testing

@testable import ScoreCardData

/// A remote for tests: answers from `routes` (path contains key) or, in
/// `hang` mode, accepts the request and never answers. Counts requests started.
private final class FakeRemote: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var hang = false
  nonisolated(unsafe) static var started = 0
  nonisolated(unsafe) static var routes: [String: String] = [:]
  private static let lock = NSLock()

  static func reset(hang: Bool) {
    lock.withLock {
      Self.hang = hang
      started = 0
    }
  }
  static var requestsStarted: Int { lock.withLock { started } }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let (hang, body): (Bool, String?) = Self.lock.withLock {
      Self.started += 1
      let url = request.url!.path
      return (Self.hang, Self.routes.first { url.contains($0.key) }?.value)
    }
    if hang { return }  // never answers
    let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data((body ?? "[]").utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@Suite(.serialized) struct SavedReadTests {
  private static let eventJSON = """
    [{"name":"UFC 334","matchup":"Gane vs. Hokit","date":"2026-11-14","status":"upcoming","sherdog_id":114293,
      "link":"https://www.sherdog.com/events/UFC-334-Gane-vs-Hokit-114293","location":null}]
    """
  private static let fightsJSON = """
    [{"position":1,"main_event":true,"title_fight":false,"status":"pending","method":null,"decision":null,
      "round":null,"time_seconds":null,"winner":null,
      "one":{"name":"A","link":"https://www.sherdog.com/fighter/A-1"},
      "two":{"name":"B","link":"https://www.sherdog.com/fighter/B-2"},"category":null,"referee":null}]
    """
  private static let eventUrl = "https://www.sherdog.com/events/UFC-334-Gane-vs-Hokit-114293"
  private static let config = SupabaseConfig(url: URL(string: "https://example.invalid")!, anonKey: "k")

  private func session() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FakeRemote.self]
    return URLSession(configuration: configuration)
  }

  private func repository(cache: EventsCache) -> EventsRepository {
    let source = SupabaseEventsSource(config: Self.config, session: session(), cache: cache)
    return EventsRepository(source: source, refresher: source, cache: cache)
  }

  private func tempCache() -> EventsCache {
    EventsCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
  }

  /// Fills the device copy while the remote works.
  private func warm(_ cache: EventsCache) async throws -> EventsRepository {
    FakeRemote.reset(hang: false)
    FakeRemote.routes = ["/mma_fights": Self.fightsJSON, "/mma_events": Self.eventJSON]
    let repo = repository(cache: cache)
    _ = try await repo.upcomingEvents()
    _ = try await repo.fetchPastPage(1)
    _ = try await repo.eventFights(Self.eventUrl)
    _ = try await repo.event(Self.eventUrl)
    return repo
  }

  @Test func savedDataIsReturnedAtOnceWhenTheRemoteNeverAnswers() async throws {
    let cache = tempCache()
    _ = try await warm(cache)

    FakeRemote.reset(hang: true)
    let repo = repository(cache: cache)  // a relaunch: same disk, remote now silent
    let clock = ContinuousClock()
    let elapsed = await clock.measure {
      let upcoming = await repo.savedUpcomingEvents()
      #expect(upcoming?.first?.eventName == "UFC 334")
      let past = await repo.savedPastPages()
      #expect(past.pages[1]?.count == 1)
      #expect(await repo.savedEventFights(Self.eventUrl)?.count == 1)
      #expect(await repo.savedEvent(Self.eventUrl)?.id == "114293")
    }
    #expect(elapsed < .seconds(1))
    #expect(FakeRemote.requestsStarted == 0)  // never even asked the network
  }

  @Test func nothingSavedIsNilNotAWait() async throws {
    FakeRemote.reset(hang: true)
    let repo = repository(cache: tempCache())
    let clock = ContinuousClock()
    let elapsed = await clock.measure {
      #expect(await repo.savedUpcomingEvents() == nil)
      #expect(await repo.savedEventFights(Self.eventUrl) == nil)
      #expect(await repo.savedFighterProfile("https://www.sherdog.com/fighter/A-1") == nil)
      #expect(await repo.savedEvent(Self.eventUrl) == nil)
      #expect(await repo.savedPastPages().pages.isEmpty)
    }
    #expect(elapsed < .seconds(1))
    #expect(FakeRemote.requestsStarted == 0)
  }

  @Test func savedBrowserReadsSavedBrowseListsWithoutTheNetwork() async throws {
    let cache = tempCache()
    FakeRemote.reset(hang: false)
    FakeRemote.routes = ["/mma_browse": #"[{"id":1,"name":"Denver","subtitle":null,"count":3,"link":null}]"#]
    let repo = repository(cache: cache)
    _ = try await repo.browser?.browse(.cities, query: "", sort: .name, page: 1)

    FakeRemote.reset(hang: true)
    let rows = try await repo.savedBrowser?.browse(.cities, query: "", sort: .name, page: 1)
    #expect(rows?.first?.name == "Denver")
    #expect(FakeRemote.requestsStarted == 0)
    await #expect(throws: EventsSourceError.self) {
      try await repo.savedBrowser?.browse(.cities, query: "zzz", sort: .name, page: 1)
    }
  }

  @Test func savedCopyNeverRefreshesAnEmptyCard() async throws {
    // An empty card was saved (the server had nothing yet); the live source
    // would ask the backend to scrape it, the saved copy must not.
    let cache = tempCache()
    FakeRemote.reset(hang: false)
    FakeRemote.routes = ["/mma_fights": "[]", "/functions": "{}"]
    let repo = repository(cache: cache)
    _ = try await repo.browser?.eventFights(Self.eventUrl)
    FakeRemote.reset(hang: true)
    await #expect(throws: EventsSourceError.self) { try await repo.browser?.saved.eventFights(Self.eventUrl) }
    #expect(FakeRemote.requestsStarted == 0)
  }

  @Test func directScrapingServesTheCachedCopyToo() async throws {
    struct Silent: EventsSource {
      func upcomingEvents() async throws -> [MmaEvent] { try await Task.sleep(for: .seconds(60)); return [] }
      func pastEvents(page: Int) async throws -> EventsPage { throw EventsSourceError("x") }
      func eventFights(_ eventUrl: String) async throws -> [EventFight] { throw EventsSourceError("x") }
      func fighterProfile(_ fighterUrl: String) async throws -> FighterProfile { throw EventsSourceError("x") }
    }
    let event = MmaEvent(
      id: "1", eventName: "UFC 1", matchup: nil, dateUtc: .distantPast, location: "", url: "u", isUpcoming: true)
    let cache = tempCache()
    await cache.saveUpcoming([event])
    let repo = EventsRepository(source: Silent(), cache: cache)
    let clock = ContinuousClock()
    let elapsed = await clock.measure { #expect(await repo.savedUpcomingEvents() == [event]) }
    #expect(elapsed < .seconds(1))
  }
}
