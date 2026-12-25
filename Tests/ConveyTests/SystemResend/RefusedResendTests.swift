import Foundation
import Testing
@testable import Convey

/// Each test drops a real connection after the server has read the request, which makes URLSession
/// send the request again by itself.
@Suite("Refusing the system's resend", .timeLimit(.minutes(1)))
struct RefusedResendTests {
	struct Setup: Sendable, CustomTestStringConvertible {
		let resets: Bool
		let followsRedirects: Bool
		let hasEvaluator: Bool
		var drop: ScriptedHTTPServer.Reply { resets ? .reset : .close }
		/// Never consulted over plain HTTP, but having one selects a different session delegate.
		var evaluator: ServerTrustEvaluator? {
			guard hasEvaluator else { return nil }
			return { _, _ in false }
		}
		var testDescription: String { "\(resets ? "reset" : "close"), redirects \(followsRedirects), evaluator \(hasEvaluator)" }

		static let all = [false, true].flatMap { resets in
			[false, true].flatMap { follows in [false, true].map { Setup(resets: resets, followsRedirects: follows, hasEvaluator: $0) } }
		}
	}

	@Test("A resent request fails as a lost connection", arguments: Setup.all, [false, true])
	@ConveyActor
	func resendIsRefused(setup: Setup, concurrentQueue: Bool) async throws {
		let device = try await ScriptedHTTPServer(setup.drop)
		defer { device.stop() }
		let server = ResendTestServer(device.url(), followsRedirects: setup.followsRedirects, evaluator: setup.evaluator, downloadQueue: concurrentQueue ? OperationQueue() : nil)

		let error = await #expect(throws: URLError.self) { try await ConsumingTask(server: server).download() }
		#expect(error?.code == .networkConnectionLost)
		#expect(device.requestCount == 2)
	}

	@Test("By default the resend's answer is returned", arguments: Setup.all)
	@ConveyActor
	func resendIsAllowedByDefault(setup: Setup) async throws {
		let device = try await ScriptedHTTPServer(setup.drop)
		defer { device.stop() }
		let server = ResendTestServer(device.url(), followsRedirects: setup.followsRedirects, evaluator: setup.evaluator)

		let response = try await DefaultResendTask(server: server).download()
		#expect(String(data: response.data, encoding: .utf8) == ScriptedHTTPServer.body(2))
		#expect(device.requestCount == 2)
	}

	@Test("The lost connection is reported even when the resend gets an HTTP error")
	@ConveyActor
	func resendAnsweredWithErrorStatus() async throws {
		let device = try await ScriptedHTTPServer(.close, .answer(status: 404))
		defer { device.stop() }

		let error = await #expect(throws: URLError.self) { try await ConsumingTask(server: ResendTestServer(device.url())).download() }
		#expect(error?.code == .networkConnectionLost)
		#expect(device.requestCount == 2)
	}

	@Test("A retry after a refused resend starts clean")
	@ConveyActor
	func retryAfterRefusedResend() async throws {
		let device = try await ScriptedHTTPServer(.close)
		defer { device.stop() }
		let task = ConsumingTask(server: ResendTestServer(device.url()), retries: 1)

		let response = try await task.download()
		#expect(String(data: response.data, encoding: .utf8) == ScriptedHTTPServer.body(3))
		#expect(task.retriedErrors.value == [.networkConnectionLost])
		#expect(device.requestCount == 3)
	}

	@Test("A resend to a pinned self-signed device is refused")
	@available(macOS 26, iOS 26, *) @ConveyActor
	func resendIsRefusedOverHTTPS() async throws {
		let device = try await LocalHTTPSServer.start(droppedRequests: 1)
		defer { device.stop() }
		let server = ResendTestServer(device.baseURL, evaluator: pinning(try SelfSignedIdentity.certificateData()))

		let error = await #expect(throws: URLError.self) { try await ConsumingTask(server: server).download() }
		#expect(error?.code == .networkConnectionLost)
		#expect(device.requestCount == 2)
	}
}
