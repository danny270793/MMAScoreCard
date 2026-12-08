import Foundation
import ScoreCardCore
import ScoreCardData

/// Loading / data / error for one resource. A failed refresh keeps the last
/// good data; `.failed` is only reached when there is nothing to show.
/// `.loading` is only for a first read with nothing saved on the device.
enum Loadable<T: Equatable> {
  case loading
  case loaded(T)
  case failed

  var value: T? {
    if case .loaded(let v) = self { return v }
    return nil
  }

  /// Runs `fetch`; on error keeps what was already loaded. Unchanged data
  /// returns `self`, so the screen isn't redrawn for nothing.
  func reloaded(_ fetch: () async throws -> T) async -> Loadable<T> {
    do {
      let fresh = try await fetch()
      if let current = value, current == fresh { return self }
      return .loaded(fresh)
    } catch {
      return value == nil ? .failed : self
    }
  }
}

/// Upcoming and past event lists, shared by their tabs and Search.
///
/// Data comes from Supabase (the on-device cache only fills in when offline);
/// pull-to-refresh asks the backend to re-read Sherdog first. Without
/// `MMAConfig.plist` the app scrapes Sherdog itself, cache first.
@MainActor @Observable
final class EventsStore {
  let repo: EventsRepository

  private(set) var upcoming: Loadable<[MmaEvent]> = .loading

  private var pastPages: [Int: [MmaEvent]] = [:]
  private(set) var past: [MmaEvent] = []
  private(set) var pastHasMore = true
  private(set) var pastLoading = false
  private(set) var pastFailed = false
  private var pastStarted = false

  /// False while the device has no connection; the app then shows its saved copy.
  private(set) var isOnline = true
  @ObservationIgnored private var networkTask: Task<Void, Never>?

  init(repo: EventsRepository = .live()) {
    self.repo = repo
  }

  /// Follows the connection: the banner shows while offline, and coming back
  /// online reads the lists again so the device copy catches up. There is no
  /// outbox: the app has nothing the user writes.
  func watchNetwork() {
    guard networkTask == nil, repo.readsFromBackend else { return }
    networkTask = Task {
      await ConnectivityTracker.watch(
        NetworkMonitor().updates,
        onChange: { online in await MainActor.run { self.isOnline = online } },
        onReconnect: { await self.refreshAfterReconnect() })
    }
  }

  /// Reads the lists again from the backend without asking it to re-scrape.
  func refreshAfterReconnect() async {
    await loadUpcoming()
    if pastStarted { await loadPastPage(1) }
  }

  /// Shows the saved list at once, then reads the backend behind the scenes
  /// and swaps it in only if it changed. Only a first launch with nothing
  /// saved shows the loader.
  func loadUpcoming(refresh: Bool = false) async {
    if upcoming.value == nil, let saved = await repo.savedUpcomingEvents() { upcoming = .loaded(saved) }
    upcoming = await upcoming.reloaded { try await repo.upcomingEvents(refresh: refresh) }
  }

  /// Shows every cached past page, then reads page 1 (always from the
  /// backend; from Sherdog only when nothing is cached).
  func loadPast() async {
    guard !pastStarted else { return }
    pastStarted = true
    let cached = await repo.savedPastPages()
    pastPages = cached.pages
    pastHasMore = cached.hasMore
    flatten()
    if pastPages.isEmpty || repo.readsFromBackend { await loadPastPage(1, background: !pastPages.isEmpty) }
  }

  /// Pull-to-refresh: the backend re-reads Sherdog, then page 1 is read again.
  func refreshPast() async {
    await repo.refreshEventLists()
    await loadPastPage(1)
  }

  /// Infinite scroll: the page after the last one loaded.
  func loadNextPastPage() async {
    guard !pastLoading, pastHasMore || pastPages.isEmpty else { return }
    await loadPastPage((pastPages.keys.max() ?? 0) + 1)
  }

  /// `background`: a revalidation of what is already on screen, so it
  /// neither shows the loading row nor reports a failure.
  private func loadPastPage(_ page: Int, background: Bool = false) async {
    if !background { pastLoading = true }
    defer { if !background { pastLoading = false } }
    do {
      let result = try await repo.fetchPastPage(page)
      pastFailed = false
      guard pastPages[page] != result.events || pastHasMore != result.hasMore else { return }
      pastPages[page] = result.events
      // Revalidating page 1 must not cut off the later pages already shown.
      if !background || pastPages.keys.max() == page { pastHasMore = result.hasMore }
      flatten()
    } catch {
      if !background { pastFailed = true }
    }
  }

  private func flatten() {
    past = pastPages.keys.sorted().flatMap { pastPages[$0] ?? [] }
  }
}
