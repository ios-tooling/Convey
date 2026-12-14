import Foundation
import Testing
@testable import Convey

/// Each test talks to a real in-process HTTPS server whose self-signed certificate fails system
/// trust, the situation a network scanner puts a client in.
@Suite("Per-server certificate trust", .timeLimit(.minutes(1)))
struct ServerTrustEvaluatorTests {
	@Test("Without an evaluator, the system still refuses a self-signed certificate", arguments: [true, false])
	@available(macOS 26, iOS 26, *) @ConveyActor
	func defaultHandlingIsUnchanged(followsRedirects: Bool) async throws {
		let device = try await LocalHTTPSServer.start()
		defer { device.stop() }
		let server = TrustTestServer(device.baseURL, evaluator: nil)
		server.configuration.followsHTTPRedirects = followsRedirects

		let error = await #expect(throws: URLError.self) { try await TrustStatusTask(server: server).download() }
		#expect(error?.code == .serverCertificateUntrusted)
		#expect(device.requestCount == 0)
	}

	@Test("An evaluator that pins the presented leaf reaches the self-signed server", arguments: [nil, ConveyNetworkInterface.loopback])
	@available(macOS 26, iOS 26, *) @ConveyActor
	func pinnedCertificateIsAccepted(interface: ConveyNetworkInterface?) async throws {
		let device = try await LocalHTTPSServer.start()
		defer { device.stop() }
		let hosts = ConveyThreadsafeMutex<[String]>([])
		let pin = pinning(try SelfSignedIdentity.certificateData())
		let server = TrustTestServer(device.baseURL, evaluator: { trust, host in
			hosts.perform { $0.append(host) }
			return pin(trust, host)
		}, interface: interface)

		let response = try await TrustStatusTask(server: server).download()
		#expect(String(data: response.data, encoding: .utf8) == LocalHTTPSServer.body)
		#expect(hosts.value.contains("127.0.0.1"))
		#expect(device.requestCount == 1)
	}

	@Test("A refused certificate fails as untrusted before the request reaches the server", arguments: [nil, ConveyNetworkInterface.loopback])
	@available(macOS 26, iOS 26, *) @ConveyActor
	func refusedCertificateFails(interface: ConveyNetworkInterface?) async throws {
		let device = try await LocalHTTPSServer.start()
		defer { device.stop() }
		let calls = ConveyThreadsafeMutex(0)
		let pin = pinning(Data("a different device".utf8))
		let server = TrustTestServer(device.baseURL, evaluator: { trust, host in
			calls.perform { $0 += 1 }
			return pin(trust, host)
		}, interface: interface)

		let error = await #expect(throws: URLError.self) { try await TrustStatusTask(server: server).download() }
		#expect(error?.code == .serverCertificateUntrusted)
		#expect(error?.isCancellation == false)
		#expect(calls.value > 0)
		#expect(device.requestCount == 0)
	}

	@Test("Streams report a refused certificate the same way")
	@available(macOS 26, iOS 26, *) @ConveyActor
	func refusedCertificateFailsStream() async throws {
		let device = try await LocalHTTPSServer.start()
		defer { device.stop() }
		let calls = ConveyThreadsafeMutex(0)
		let server = TrustTestServer(device.baseURL, evaluator: { _, _ in
			calls.perform { $0 += 1 }
			return false
		})

		let error = await #expect(throws: URLError.self) { try await TrustStatusTask(server: server).stream() }
		#expect(error?.code == .serverCertificateUntrusted)
		#expect(calls.value > 0)
		#expect(device.requestCount == 0)
	}

	@Test("Trust one server grants does not extend to another server for the same host")
	@available(macOS 26, iOS 26, *) @ConveyActor
	func trustIsScopedToItsServer() async throws {
		let device = try await LocalHTTPSServer.start()
		defer { device.stop() }
		let pinned = TrustTestServer(device.baseURL, evaluator: pinning(try SelfSignedIdentity.certificateData()))
		let stranger = TrustTestServer(device.baseURL, evaluator: nil)

		_ = try await TrustStatusTask(server: pinned).download()
		await #expect(throws: URLError.self) { try await TrustStatusTask(server: stranger).download() }
		_ = try await TrustStatusTask(server: pinned).download()
		#expect(device.requestCount == 2)
	}
}
