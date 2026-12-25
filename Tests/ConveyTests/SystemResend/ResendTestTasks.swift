import Foundation
@testable import Convey

@ConveyActor
final class ResendTestServer: ConveyServerable {
	var remote: Remote
	var configuration = ServerConfiguration()
	let downloadQueue: OperationQueue?

	init(_ url: URL, followsRedirects: Bool = true, evaluator: ServerTrustEvaluator? = nil, downloadQueue: OperationQueue? = nil) {
		remote = Remote(url, name: "Resend test")
		self.downloadQueue = downloadQueue
		configuration.followsHTTPRedirects = followsRedirects
		configuration.serverTrustEvaluator = evaluator
	}
}

/// Says nothing about resends, like every task written before the setting existed.
struct DefaultResendTask: DataDownloadingTask {
	let server: any ConveyServerable
	var configuration: TaskConfiguration? = TaskConfiguration(echoStyle: [])
}

/// A request that consumes something on the server.
struct ConsumingTask: DataDownloadingTask {
	let server: any ConveyServerable
	var configuration: TaskConfiguration? = TaskConfiguration(echoStyle: [])
	var allowsSystemResend: Bool { false }
	var retries = 0
	let retriedErrors = ConveyThreadsafeMutex<[URLError.Code?]>([])

	init(server: any ConveyServerable, retries: Int = 0) {
		self.server = server
		self.retries = retries
	}

	func retryInterval(afterError error: any Error, count: Int) -> TimeInterval? {
		retriedErrors.perform { $0.append((error as? URLError)?.code) }
		return count <= retries ? 0 : nil
	}
}
