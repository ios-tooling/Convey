import Foundation
import Network
import Security
@testable import Convey

/// An in-process HTTPS server on 127.0.0.1 that presents `SelfSignedIdentity` and answers every
/// request with `body`. It counts the requests that actually arrive, so a test can show that a
/// refused certificate stopped a request before any of it reached the server.
@available(macOS 26, iOS 26, *)
final class LocalHTTPSServer: Sendable {
	struct StartError: Error { }
	static let body = "<ScannerStatus>Idle</ScannerStatus>"

	let port: UInt16
	private let received: ConveyThreadsafeMutex<Int>
	private let runner: Task<Void, any Error>

	var requestCount: Int { received.value }
	var baseURL: URL { URL(string: "https://127.0.0.1:\(port)")! }

	private init(port: UInt16, received: ConveyThreadsafeMutex<Int>, runner: Task<Void, any Error>) {
		self.port = port
		self.received = received
		self.runner = runner
	}

	/// The first `droppedRequests` requests are read in full, then their connection closes unanswered.
	static func start(droppedRequests: Int = 0) async throws -> LocalHTTPSServer {
		guard let identity = sec_identity_create(try SelfSignedIdentity.load()) else { throw StartError() }
		let loopback = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
		let listener = try NetworkListener(using: .parameters { TLS().localIdentity(identity) }.localEndpoint(loopback))
		let (ports, continuation) = AsyncStream.makeStream(of: NWEndpoint.Port?.self)
		listener.onStateUpdate { listener, state in
			switch state {
			case .setup: break
			case .ready: continuation.yield(listener.port)
			default: continuation.yield(nil)
			}
		}
		let received = ConveyThreadsafeMutex(0)
		let runner = Task { try await listener.run { connection in try? await respond(on: connection, counting: received, droppedRequests: droppedRequests) } }
		guard let ready = await ports.first(where: { _ in true }), let port = ready else {
			runner.cancel()
			throw StartError()
		}
		return LocalHTTPSServer(port: port.rawValue, received: received, runner: runner)
	}

	func stop() { runner.cancel() }

	private static func respond(on connection: NetworkConnection<TLS>, counting received: ConveyThreadsafeMutex<Int>, droppedRequests: Int) async throws {
		var request = Data()
		while request.range(of: Data("\r\n\r\n".utf8)) == nil {
			let message = try await connection.receive(atMost: 64 * 1_024)
			request.append(message.content)
			if message.metadata.endOfStream { return }
		}
		var number = 0
		received.perform { $0 += 1; number = $0 }
		if number <= droppedRequests { return }
		let response = "HTTP/1.1 200 OK\r\nContent-Type: text/xml\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
		try await connection.send(Data(response.utf8), endOfStream: true)
	}
}
