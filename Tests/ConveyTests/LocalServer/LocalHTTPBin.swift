import Foundation
@testable import Convey

/// The few httpbin endpoints the tests use, served from this process so no request leaves the Mac.
/// The server starts on first use and is shared by every suite for the life of the process.
enum LocalHTTPBin {
	static var baseURL: URL { server.url() }

	/// For tasks that use `ConveyServer.default`. Always sets the same value, so suites may call it in parallel.
	@ConveyActor static func useAsDefaultServer() { ConveyServer.default.remote = Remote(baseURL, name: "Test") }

	private static let server: LoopbackHTTPServer = {
		do {
			return try LoopbackHTTPServer(reply: reply)
		} catch {
			fatalError("LocalHTTPBin could not listen on 127.0.0.1: \(error)")
		}
	}()

	@Sendable private static func reply(to request: LoopbackHTTPServer.Request) -> LoopbackHTTPServer.Reply {
		let parts = request.path.split(separator: "/").map(String.init)
		switch (parts.first, parts.count) {
		case ("get", 1): return json(["path": request.path])
		case ("headers", 1): return json(["headers": request.headers])
		case ("status", 2):
			guard let status = Int(parts[1]) else { break }
			return status == 204 ? .answer(status: status, body: nil) : json(["status": status], status: status)
		case ("delay", 2):
			guard let delay = TimeInterval(parts[1]) else { break }
			return json(["delay": delay], delay: delay)
		default: break
		}
		return .answer(status: 404, body: "LocalHTTPBin has no \(request.path)")
	}

	private static func json(_ object: [String: Any], status: Int = 200, delay: TimeInterval = 0) -> LoopbackHTTPServer.Reply {
		let body = try! JSONSerialization.data(withJSONObject: object)
		return .answer(status: status, headers: ["Content-Type": "application/json"], body: String(decoding: body, as: UTF8.self), delay: delay)
	}
}
