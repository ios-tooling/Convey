import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Select once per session so one server's policy cannot affect a concurrent request.
final class ConveySessionDelegate: NSObject, URLSessionTaskDelegate {
	static func delegate(followingRedirects: Bool, trustEvaluator: ServerTrustEvaluator?, allowsSystemResend: Bool) -> ConveySessionDelegate? {
		if trustEvaluator != nil || !allowsSystemResend { return ConveySessionDelegate(followingRedirects: followingRedirects, trustEvaluator: trustEvaluator) }
		return followingRedirects ? nil : rejectRedirects
	}

	private static let rejectRedirects = ConveySessionDelegate(followingRedirects: false, trustEvaluator: nil)

	let followsRedirects: Bool
	let trustEvaluator: ServerTrustEvaluator?
	/// Set once this session's evaluator refuses a certificate.
	let rejectedServerTrust = ConveyThreadsafeMutex(false)
	/// Whether the system resent this session's latest request. Meaningless on the shared `rejectRedirects`.
	let wasResent = ConveyThreadsafeMutex(false)

	private init(followingRedirects: Bool, trustEvaluator: ServerTrustEvaluator?) {
		self.followsRedirects = followingRedirects
		self.trustEvaluator = trustEvaluator
	}

	func urlSession(_ session: URLSession, task: URLSessionTask,
					willPerformHTTPRedirection response: HTTPURLResponse,
					newRequest request: URLRequest,
					completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
		completionHandler(followsRedirects ? request : nil)
	}

	/// A transaction that sent its request, got no response and was followed by another is one the system resent.
	/// Set for every task, so a retry in the same session starts clean.
	func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
		wasResent.set(metrics.transactionMetrics.dropLast().contains { $0.response == nil && $0.countOfRequestHeaderBytesSent > 0 })
	}

	/// Task-level so streams (`bytes(for:)`) are covered too; with no session-level handler,
	/// URLSession routes server-trust challenges here for every task.
	func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
		let space = challenge.protectionSpace
		guard let trustEvaluator, space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust else {
			completionHandler(.performDefaultHandling, nil)
			return
		}
		if trustEvaluator(trust, space.host) {
			completionHandler(.useCredential, URLCredential(trust: trust))
		} else {
			rejectedServerTrust.set(true)
			completionHandler(.cancelAuthenticationChallenge, nil)
		}
	}
}
