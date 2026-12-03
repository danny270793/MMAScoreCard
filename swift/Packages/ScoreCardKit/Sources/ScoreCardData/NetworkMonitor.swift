import Foundation
import Network

/// Reports when the device gains or loses its connection.
public final class NetworkMonitor: Sendable {
  public let updates: AsyncStream<Bool>
  private let monitor: NWPathMonitor

  public init() {
    let (stream, continuation) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingNewest(1))
    updates = stream
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { path in continuation.yield(path.status == .satisfied) }
    monitor.start(queue: DispatchQueue(label: "mmascorecard.network", qos: .utility))
    self.monitor = monitor
    continuation.onTermination = { _ in monitor.cancel() }
  }

  deinit { monitor.cancel() }
}

/// Follows connectivity updates and says when the device came back online.
public struct ConnectivityTracker: Sendable {
  /// Assumed online until the monitor says otherwise, so the offline banner
  /// never flashes at launch.
  public private(set) var isOnline: Bool

  public init(isOnline: Bool = true) { self.isOnline = isOnline }

  /// Records an update; true only when it is a change from offline to online
  /// (the moment to refresh the device copy).
  public mutating func update(_ online: Bool) -> Bool {
    let reconnected = online && !isOnline
    isOnline = online
    return reconnected
  }

  /// Runs through `updates`, calling `onChange` with the new state of every
  /// update that changes it and `onReconnect` after the ones that come back online.
  public static func watch(
    _ updates: some AsyncSequence<Bool, Never>,
    onChange: @Sendable (Bool) async -> Void = { _ in },
    onReconnect: @Sendable () async -> Void
  ) async {
    var tracker = ConnectivityTracker()
    for await online in updates {
      let before = tracker.isOnline
      let reconnected = tracker.update(online)
      if before != online { await onChange(online) }
      if reconnected { await onReconnect() }
    }
  }
}
