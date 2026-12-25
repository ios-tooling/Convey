import Foundation
import Network
@testable import Convey

/// A plain-HTTP server on 127.0.0.1 that treats each request it receives according to a script.
/// An answer's body is the request's number, as a scanner's `NextDocument` hands out the next page.
final class ScriptedHTTPServer: Sendable {
	enum Reply: Sendable {
		/// Read the whole request, then close the connection normally without answering.
		case close
		/// Read the whole request, then reset the connection without answering.
		case reset
		case answer(status: Int = 200, headers: [String: String] = [:])
	}

	struct StartError: Error { }

	private let listener: NWListener
	private let script: [Reply]
	private let received = ConveyThreadsafeMutex(0)
	private let queue = DispatchQueue(label: "ScriptedHTTPServer")

	var requestCount: Int { received.value }
	func url(host: String = "127.0.0.1") -> URL { URL(string: "http://\(host):\(listener.port!.rawValue)")! }
	static func body(_ number: Int) -> String { "page \(number)" }

	/// Requests past the end of `script` are answered with a 200.
	init(_ script: Reply...) async throws {
		self.script = script
		let parameters = NWParameters.tcp
		parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
		listener = try NWListener(using: parameters)
		let (ready, continuation) = AsyncStream.makeStream(of: Bool.self)
		listener.stateUpdateHandler = { state in
			switch state {
			case .setup, .waiting: break
			case .ready: continuation.yield(true)
			default: continuation.yield(false)
			}
		}
		listener.newConnectionHandler = { [weak self] connection in
			guard let self else { return connection.cancel() }
			connection.start(queue: queue)
			receive(on: connection, request: Data())
		}
		listener.start(queue: queue)
		guard await ready.first(where: { _ in true }) == true else { throw StartError() }
	}

	func stop() { listener.cancel() }

	private func receive(on connection: NWConnection, request: Data) {
		connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1_024) { [self] content, _, isComplete, error in
			let request = request + (content ?? Data())
			if request.range(of: Data("\r\n\r\n".utf8)) != nil {
				reply(on: connection)
			} else if isComplete || error != nil {
				connection.cancel()
			} else {
				receive(on: connection, request: request)
			}
		}
	}

	private func reply(on connection: NWConnection) {
		var number = 0
		received.perform { $0 += 1; number = $0 }
		switch number <= script.count ? script[number - 1] : .answer() {
		case .close: connection.cancel()
		case .reset: connection.forceCancel()
		case .answer(let status, let headers):
			let body = Self.body(number)
			let fields = headers.merging(["Content-Length": "\(body.utf8.count)", "Connection": "close", "Cache-Control": "no-store"]) { given, _ in given }
			let head = "HTTP/1.1 \(status) Scripted\r\n" + fields.map { "\($0): \($1)\r\n" }.joined() + "\r\n"
			connection.send(content: Data((head + body).utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
		}
	}
}
