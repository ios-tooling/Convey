import Foundation
import Network

/// A plain-HTTP server on 127.0.0.1, on a free port, that asks a closure how to treat each request.
/// Every connection carries one request. Requests' bodies are not read.
final class LoopbackHTTPServer: Sendable {
	struct Request: Sendable {
		/// Without the query.
		let path: String
		let headers: [String: String]
	}

	enum Reply: Sendable {
		/// Close the connection normally without answering.
		case close
		/// Reset the connection without answering.
		case reset
		/// A nil body sends neither a body nor a `Content-Length`, as a 204 requires.
		case answer(status: Int, headers: [String: String] = [:], body: String?, delay: TimeInterval = 0)
	}

	struct StartError: Error { }

	private let listener: NWListener
	private let queue = DispatchQueue(label: "LoopbackHTTPServer")
	private let reply: @Sendable (Request) -> Reply

	func url(host: String = "127.0.0.1") -> URL { URL(string: "http://\(host):\(listener.port!.rawValue)")! }

	/// Returns once the server is listening. The wait is safe on any thread: the listener reports to `queue`.
	init(reply: @escaping @Sendable (Request) -> Reply) throws {
		self.reply = reply
		let parameters = NWParameters.tcp
		parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
		listener = try NWListener(using: parameters)
		let settled = DispatchSemaphore(value: 0)
		listener.stateUpdateHandler = { state in
			switch state {
			case .setup, .waiting: break
			default: settled.signal()
			}
		}
		listener.newConnectionHandler = { [weak self] connection in
			guard let self else { return connection.cancel() }
			connection.start(queue: queue)
			receive(on: connection, request: Data())
		}
		listener.start(queue: queue)
		guard settled.wait(timeout: .now() + 10) == .success, case .ready = listener.state else {
			listener.cancel()
			throw StartError()
		}
	}

	func stop() { listener.cancel() }

	private func receive(on connection: NWConnection, request: Data) {
		connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1_024) { [self] content, _, isComplete, error in
			let request = request + (content ?? Data())
			if let end = request.range(of: Data("\r\n\r\n".utf8)) {
				answer(Request(head: request[..<end.lowerBound]), on: connection)
			} else if isComplete || error != nil {
				connection.cancel()
			} else {
				receive(on: connection, request: request)
			}
		}
	}

	private func answer(_ request: Request, on connection: NWConnection) {
		switch reply(request) {
		case .close: connection.cancel()
		case .reset: connection.forceCancel()
		case .answer(let status, let headers, let body, let delay):
			var fields = ["Connection": "close", "Cache-Control": "no-store"]
			if let body { fields["Content-Length"] = "\(body.utf8.count)" }
			fields.merge(headers) { _, given in given }
			let head = "HTTP/1.1 \(status) Loopback\r\n" + fields.map { "\($0): \($1)\r\n" }.joined() + "\r\n"
			let send: @Sendable () -> Void = {
				connection.send(content: Data((head + (body ?? "")).utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
			}
			if delay > 0 { queue.asyncAfter(deadline: .now() + delay, execute: send) } else { send() }
		}
	}
}

private extension LoopbackHTTPServer.Request {
	init(head: Data) {
		let lines = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n")
		let target = lines[0].split(separator: " ").dropFirst().first ?? "/"
		path = String(target.prefix { $0 != "?" })
		let fields = lines.dropFirst().compactMap { line -> (String, String)? in
			guard let colon = line.firstIndex(of: ":") else { return nil }
			return (String(line[..<colon]), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
		}
		headers = Dictionary(fields) { "\($0), \($1)" }
	}
}
