import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Select once per session so one server's policy cannot affect a concurrent request.
final class ConveySessionDelegate: NSObject, URLSessionTaskDelegate {
	static func delegate(followingRedirects: Bool, trustEvaluator: ServerTrustEvaluator?) -> ConveySessionDelegate? {
		if let trustEvaluator { return ConveySessionDelegate(followingRedirects: followingRedirects, trustEvaluator: trustEvaluator) }
		return followingRedirects ? nil : rejectRedirects
	}

	private static let rejectRedirects = ConveySessionDelegate(followingRedirects: false, trustEvaluator: nil)

	let followsRedirects: Bool
	let trustEvaluator: ServerTrustEvaluator?
	/// Set once this session's evaluator refuses a certificate.
	let rejectedServerTrust = ConveyThreadsafeMutex(false)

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
