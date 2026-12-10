import Connect
import Foundation
import SwiftProtobuf

/// A `ProtocolClient` whose async unary call always returns once its task is
/// cancelled (#2810).
///
/// ⚠️ CONNECT-SWIFT DROPS A CALL CANCELLED IN ITS INTERCEPTORS. `ProtocolClient
/// .unary` marks the call cancelled; when the interceptor chain finishes after
/// that, it returns without sending — and without calling `completion`. Its
/// async wrapper (`UnaryAsyncWrapper.send`) waits on a checked continuation
/// that is then never resumed: "SWIFT TASK CONTINUATION MISUSE: send() leaked
/// its continuation", the cancelled call never returns, and whatever awaits
/// it stays suspended for the session. Our `AuthInterceptor` proceeds from a
/// `Task` after `await tokenProvider.validAccessToken()`, so any call
/// cancelled during that wait — a pan, a newer query, a page closed — was
/// lost. connect-swift 1.2.3 (the latest) and its `main` are the same.
///
/// Here the async unary rides the callback API with a continuation of our
/// own, resumed exactly once: by the response, or by the task's cancellation
/// with `.canceled` (the request is cancelled too, so nothing is sent if it
/// had not gone yet). Everything else is the wrapped client's.
public final class CancellationSafeClient: ProtocolClientInterface, Sendable {
    private let inner: any ProtocolClientInterface

    public init(wrapping inner: any ProtocolClientInterface) {
        self.inner = inner
    }

    // MARK: - Async unary

    public func unary<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, idempotencyLevel: IdempotencyLevel, request: Input, headers: Headers
    ) async -> ResponseMessage<Output> {
        let call = OnceCall<Output>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard call.begin(continuation) else { return }
                let cancelable = inner.unary(
                    path: path, idempotencyLevel: idempotencyLevel, request: request, headers: headers
                ) { (response: ResponseMessage<Output>) in
                    call.finish(response)
                }
                call.attach(cancelable)
            }
        } onCancel: {
            call.cancel()
        }
    }

    // MARK: - Everything else, as the wrapped client does it

    @discardableResult
    public func unary<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, idempotencyLevel: IdempotencyLevel, request: Input, headers: Headers,
        completion: @escaping @Sendable (ResponseMessage<Output>) -> Void
    ) -> Cancelable {
        inner.unary(
            path: path, idempotencyLevel: idempotencyLevel, request: request, headers: headers, completion: completion
        )
    }

    public func bidirectionalStream<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, headers: Headers, onResult: @escaping @Sendable (StreamResult<Output>) -> Void
    ) -> any BidirectionalStreamInterface<Input> {
        inner.bidirectionalStream(path: path, headers: headers, onResult: onResult)
    }

    public func clientOnlyStream<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, headers: Headers, onResult: @escaping @Sendable (StreamResult<Output>) -> Void
    ) -> any ClientOnlyStreamInterface<Input> {
        inner.clientOnlyStream(path: path, headers: headers, onResult: onResult)
    }

    public func serverOnlyStream<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, headers: Headers, onResult: @escaping @Sendable (StreamResult<Output>) -> Void
    ) -> any ServerOnlyStreamInterface<Input> {
        inner.serverOnlyStream(path: path, headers: headers, onResult: onResult)
    }

    public func bidirectionalStream<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, headers: Headers
    ) -> any BidirectionalAsyncStreamInterface<Input, Output> {
        inner.bidirectionalStream(path: path, headers: headers)
    }

    public func clientOnlyStream<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, headers: Headers
    ) -> any ClientOnlyAsyncStreamInterface<Input, Output> {
        inner.clientOnlyStream(path: path, headers: headers)
    }

    public func serverOnlyStream<Input: ProtobufMessage, Output: ProtobufMessage>(
        path: String, headers: Headers
    ) -> any ServerOnlyAsyncStreamInterface<Input, Output> {
        inner.serverOnlyStream(path: path, headers: headers)
    }
}

/// One async unary call's state, behind a lock: its continuation, resumed
/// exactly once, and the request to cancel.
private final class OnceCall<Output: ProtobufMessage>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<ResponseMessage<Output>, Never>?
    private var cancelable: Cancelable?
    private var isCancelled = false
    private var isDone = false

    /// Takes the continuation; false (and resumed with `.canceled`) when the
    /// task was cancelled before the call began.
    func begin(_ continuation: CheckedContinuation<ResponseMessage<Output>, Never>) -> Bool {
        lock.lock()
        guard !isCancelled else {
            isDone = true
            lock.unlock()
            continuation.resume(returning: Self.canceled)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    /// The request, to cancel; at once if the task was cancelled meanwhile.
    func attach(_ cancelable: Cancelable) {
        lock.lock()
        let cancelNow = isCancelled
        self.cancelable = cancelable
        lock.unlock()
        if cancelNow { cancelable.cancel() }
    }

    /// The response: resumes the call, unless it already returned.
    func finish(_ response: ResponseMessage<Output>) {
        resume(with: response)
    }

    /// The task was cancelled: the request is cancelled and the call returns
    /// `.canceled` now, whatever the request does after.
    func cancel() {
        lock.lock()
        isCancelled = true
        let cancelable = cancelable
        lock.unlock()
        cancelable?.cancel()
        resume(with: Self.canceled)
    }

    private func resume(with response: ResponseMessage<Output>) {
        lock.lock()
        guard !isDone, let continuation else {
            lock.unlock()
            return
        }
        isDone = true
        self.continuation = nil
        lock.unlock()
        continuation.resume(returning: response)
    }

    static var canceled: ResponseMessage<Output> {
        ResponseMessage(code: .canceled, result: .failure(.canceled()))
    }
}
