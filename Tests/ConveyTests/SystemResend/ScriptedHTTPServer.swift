import Foundation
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

	private let server: LoopbackHTTPServer
	private let received: ConveyThreadsafeMutex<Int>

	var requestCount: Int { received.value }
	func url(host: String = "127.0.0.1") -> URL { server.url(host: host) }
	static func body(_ number: Int) -> String { "page \(number)" }

	/// Requests past the end of `script` are answered with a 200.
	init(_ script: Reply...) async throws {
		let received = ConveyThreadsafeMutex(0)
		self.received = received
		server = try LoopbackHTTPServer { _ in
			var number = 0
			received.perform { $0 += 1; number = $0 }
			switch number <= script.count ? script[number - 1] : .answer() {
			case .close: return .close
			case .reset: return .reset
			case .answer(let status, let headers): return .answer(status: status, headers: headers, body: Self.body(number))
			}
		}
	}

	func stop() { server.stop() }
}
