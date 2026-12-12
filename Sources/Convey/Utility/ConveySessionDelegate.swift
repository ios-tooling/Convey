import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Select once per session so one server's policy cannot affect a concurrent request.
final class ConveySessionDelegate: NSObject, URLSessionTaskDelegate {
	static func delegate(followingRedirects: Bool) -> ConveySessionDelegate? {
		followingRedirects ? nil : rejectRedirects
	}

	private static let rejectRedirects = ConveySessionDelegate()

	func urlSession(_ session: URLSession, task: URLSessionTask,
					willPerformHTTPRedirection response: HTTPURLResponse,
					newRequest request: URLRequest,
					completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
		completionHandler(nil)
	}
}
