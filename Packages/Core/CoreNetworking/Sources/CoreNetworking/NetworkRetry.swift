import Foundation

/// Asks again, in place, when a short call got no answer from the network
/// (#3107).
///
/// Around a post's files, the calls are short and the files are not: a call
/// that fell in a tunnel must not cost the video on its way beside it, nor send
/// it all again.
///
/// ⚠️ THE APP MAY BE STOPPED WHILE IT WAITS: iOS gives a woken app about half a
/// minute. The wait is then over by the time the app runs again, and the same
/// call goes out: nothing was given up meanwhile.
///
/// ⚠️ ONLY FOR A CALL THAT MAY BE MADE TWICE: its first answer may be what got
/// lost. A refusal is final, and is not asked again.
public struct NetworkRetry: Sendable {
    public static let none = NetworkRetry(delays: [])
    /// About a minute and a half in all.
    public static let patient = NetworkRetry(delays: [1, 2, 4, 8, 15, 30, 30].map { .seconds($0) })

    private let delays: [Duration]
    private let pause: @Sendable (Duration) async throws -> Void

    /// - Parameter pause: how a wait is spent; a test holds it.
    public init(
        delays: [Duration], pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.delays = delays
        self.pause = pause
    }

    public func run<T>(
        _ step: String, isolation: isolated (any Actor)? = #isolation, _ call: () async throws -> T
    ) async throws -> T {
        for delay in delays {
            do {
                return try await call()
            } catch {
                switch NetworkFailure.of(error) {
                case .offline, .timeout: break
                default: throw error
                }
                PublishTrace.note("\(step) got no answer, again in \(delay)")
                try await pause(delay)
            }
        }
        return try await call()
    }
}
