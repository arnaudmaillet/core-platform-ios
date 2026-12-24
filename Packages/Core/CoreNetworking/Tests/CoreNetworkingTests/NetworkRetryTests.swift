import Foundation
import Testing
@testable import CoreNetworking

/// A short call beside a post's files, when the network goes (#3107).
struct NetworkRetryTests {
    private final class Calls {
        var made = 0
        var failures: [URLError.Code]
        init(failures: [URLError.Code]) { self.failures = failures }

        func answer() throws -> String {
            made += 1
            if !failures.isEmpty { throw URLError(failures.removeFirst()) }
            return "answer"
        }
    }

    private let retry = NetworkRetry(delays: [.zero, .zero])

    @Test func noAnswerIsAskedForAgain() async throws {
        let calls = Calls(failures: [.notConnectedToInternet, .timedOut])
        let answer = try await retry.run("a call") { try calls.answer() }
        #expect(answer == "answer")
        #expect(calls.made == 3)
    }

    @Test func itIsNotAskedForEver() async {
        let calls = Calls(failures: Array(repeating: .notConnectedToInternet, count: 9))
        await #expect(throws: URLError.self) { try await retry.run("a call") { try calls.answer() } }
        #expect(calls.made == 3)
        let once = Calls(failures: [.notConnectedToInternet])
        await #expect(throws: URLError.self) { try await NetworkRetry.none.run("a call") { try once.answer() } }
        #expect(once.made == 1)
    }

    /// The server's word is final, and so is the caller's.
    @Test func aRefusalIsNotAskedAgain() async {
        for final in [URLError.Code.badServerResponse, .cancelled] {
            let calls = Calls(failures: [final])
            await #expect(throws: URLError.self) { try await retry.run("a call") { try calls.answer() } }
            #expect(calls.made == 1)
        }
    }
}
