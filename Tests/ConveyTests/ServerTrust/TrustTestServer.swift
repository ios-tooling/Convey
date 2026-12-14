import Foundation
import Security
@testable import Convey

/// One device, one server: the shape a scanner app uses, so each device's trust stays its own.
@ConveyActor
final class TrustTestServer: ConveyServerable {
	var remote: Remote
	var configuration = ServerConfiguration()

	init(_ url: URL, evaluator: ServerTrustEvaluator?, interface: ConveyNetworkInterface? = nil) {
		remote = Remote(url, name: "Self-signed device")
		configuration.serverTrustEvaluator = evaluator
		configuration.requiredNetworkInterface = interface
	}
}

struct TrustStatusTask: DataDownloadingTask {
	let server: any ConveyServerable
	var configuration: TaskConfiguration? = TaskConfiguration(echoStyle: [])
	var path: String { "eSCL/ScannerStatus" }
}

/// What a client pinning a device does: read the leaf certificate the server presents
/// and compare it with the one saved when the owner added that device.
func pinning(_ pinned: Data) -> ServerTrustEvaluator {
	{ trust, _ in
		guard let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { return false }
		return SecCertificateCopyData(leaf) as Data == pinned
	}
}
