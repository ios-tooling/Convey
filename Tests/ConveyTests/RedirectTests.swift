import Foundation
import Testing
@testable import Convey

@Suite("HTTP redirect policy")
struct RedirectTests {
	@ConveyActor
	private final class Server: ConveyServerable {
		var remote = Remote(URL(string: "https://source.example")!, name: "Redirect test")
		var configuration = ServerConfiguration()
	}

	private struct Request: DataDownloadingTask {
		let server: any ConveyServerable
		var configuration: TaskConfiguration?
	}

	@Test @ConveyActor
	func policyIsCapturedPerSession() async throws {
		let server = Server()
		#expect(server.configuration.followsHTTPRedirects)
		let task = Request(server: server)
		let original = try await server.session(for: task)
		defer { original.finish() }
		server.configuration.followsHTTPRedirects = false
		let restricted = try await server.session(for: task)
		defer { restricted.finish() }
		server.configuration.followsHTTPRedirects = true
		#expect(!(original.session.delegate is ConveySessionDelegate))
		let delegate = try #require(restricted.session.delegate as? ConveySessionDelegate)
		let session = restricted.session
		let source = server.remote.url
		let pending = session.dataTask(with: source)
		defer { pending.cancel() }
		for code in [301, 302, 303, 307, 308] {
			let location = URL(string: "https://target.example/other")!
			let response = try #require(HTTPURLResponse(url: source, statusCode: code, httpVersion: nil,
														headerFields: ["Location": location.absoluteString]))
			let redirected: URLRequest? = await withCheckedContinuation { continuation in
				delegate.urlSession(session, task: pending, willPerformHTTPRedirection: response,
									 newRequest: URLRequest(url: location)) { continuation.resume(returning: $0) }
			}
			#expect(redirected == nil)
		}
	}
}
