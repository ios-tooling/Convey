import Foundation
import Testing
@testable import Convey

/// Refusing resends must not fail a request that was only sent once.
@Suite("Requests that were not resent", .timeLimit(.minutes(1)))
struct UnaffectedRequestTests {
	@Test("A normal request succeeds", arguments: [true, false])
	@ConveyActor
	func normalRequest(followsRedirects: Bool) async throws {
		let device = try await ScriptedHTTPServer()
		defer { device.stop() }

		let response = try await ConsumingTask(server: ResendTestServer(device.url(), followsRedirects: followsRedirects)).download()
		#expect(String(data: response.data, encoding: .utf8) == ScriptedHTTPServer.body(1))
		#expect(device.requestCount == 1)
	}

	@Test("A followed redirect is not a resend")
	@ConveyActor
	func followedRedirect() async throws {
		let device = try await ScriptedHTTPServer(.answer(status: 302, headers: ["Location": "/next"]))
		defer { device.stop() }

		let response = try await ConsumingTask(server: ResendTestServer(device.url())).download()
		#expect(response.statusCode == 200)
		#expect(String(data: response.data, encoding: .utf8) == ScriptedHTTPServer.body(2))
		#expect(device.requestCount == 2)
	}

	@Test("A server that declines redirects still gets the original response")
	@ConveyActor
	func declinedRedirect() async throws {
		let device = try await ScriptedHTTPServer(.answer(status: 302, headers: ["Location": "/next"]))
		defer { device.stop() }

		let response = try await ConsumingTask(server: ResendTestServer(device.url(), followsRedirects: false)).download()
		#expect(response.statusCode == 302)
		#expect(String(data: response.data, encoding: .utf8) == ScriptedHTTPServer.body(1))
		#expect(device.requestCount == 1)
	}

	@Test("An address that refused the connection before the request was sent is not a resend")
	@ConveyActor
	func secondAddressAnswers() async throws {
		let device = try await ScriptedHTTPServer()
		defer { device.stop() }

		let response = try await ConsumingTask(server: ResendTestServer(device.url(host: "localhost"))).download()
		#expect(String(data: response.data, encoding: .utf8) == ScriptedHTTPServer.body(1))
		#expect(device.requestCount == 1)
	}

	@Test("A pinned self-signed certificate is not a resend")
	@available(macOS 26, iOS 26, *) @ConveyActor
	func pinnedCertificate() async throws {
		let device = try await LocalHTTPSServer.start()
		defer { device.stop() }
		let server = ResendTestServer(device.baseURL, evaluator: pinning(try SelfSignedIdentity.certificateData()))

		let response = try await ConsumingTask(server: server).download()
		#expect(String(data: response.data, encoding: .utf8) == LocalHTTPSServer.body)
		#expect(device.requestCount == 1)
	}

	@Test("Tasks that allow resends keep the delegate they had")
	@ConveyActor
	func delegateSelection() async throws {
		let following = ResendTestServer(URL(string: "http://127.0.0.1")!)
		let declining = ResendTestServer(URL(string: "http://127.0.0.1")!, followsRedirects: false)
		func delegate(_ task: some DownloadingTask) async throws -> ConveySessionDelegate? {
			let session = try await task.server.session(for: task)
			defer { session.finish() }
			return session.session.delegate as? ConveySessionDelegate
		}

		#expect(try await delegate(DefaultResendTask(server: following)) == nil)
		let shared = try #require(try await delegate(DefaultResendTask(server: declining)))
		#expect(try await delegate(DefaultResendTask(server: declining)) === shared)
		#expect(try await delegate(ConsumingTask(server: declining)) !== shared)
		#expect(try await delegate(ConsumingTask(server: following)) != nil)
	}
}
