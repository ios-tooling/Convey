import Foundation

extension ConveySession {
	/// URLSession reports a certificate refused by `serverTrustEvaluator` as `.cancelled`,
	/// which reads like a user cancellation; report it as the trust failure it was.
	func trustFailure(replacing error: any Error) -> any Error {
		guard (error as? URLError)?.code == .cancelled, let delegate = session.delegate as? ConveySessionDelegate, delegate.rejectedServerTrust.value else { return error }
		var userInfo: [String: Any] = [NSUnderlyingErrorKey: error]
		if let url = request.url { userInfo[NSURLErrorFailingURLErrorKey] = url }
		return URLError(.serverCertificateUntrusted, userInfo: userInfo)
	}
}
