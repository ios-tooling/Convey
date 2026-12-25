import Foundation
import Testing
@testable import Convey

/// `pages()` requests a page only when the reader asks for one. Each test has its own host, so request counts can't mix.
extension GraphQLPaginationTests {
	/// Long enough for a producer that runs ahead of its reader to send a request.
	private static let eagerWindow = Duration.milliseconds(100)

	@Test("A page is requested only when the reader asks for it")
	@ConveyActor func requestsPagesOnDemand() async throws {
		let host = "lazy.example"
		GraphQLStubProtocol.reset(host)
		var iterator = PageTask(server: GraphQLTestServer(host: host), cursor: nil).pages().makeAsyncIterator()
		try await Task.sleep(for: Self.eagerWindow)
		#expect(GraphQLStubProtocol.count(for: host) == 0)

		#expect(try await iterator.next() == [1, 2])
		try await Task.sleep(for: Self.eagerWindow)
		#expect(GraphQLStubProtocol.count(for: host) == 1)

		#expect(try await iterator.next() == [3, 4])
		#expect(GraphQLStubProtocol.count(for: host) == 2)
		#expect(try await iterator.next() == nil)
		#expect(GraphQLStubProtocol.count(for: host) == 2)
	}

	@Test("An error is thrown once and ends the stream")
	@ConveyActor func errorEndsStream() async throws {
		let host = "errorends.example"
		GraphQLStubProtocol.reset(host)
		var iterator = PageTask(server: GraphQLTestServer(host: host), cursor: nil).pages().makeAsyncIterator()
		#expect(try await iterator.next() == [1, 2])
		do {
			_ = try await iterator.next()
			Issue.record("Expected the second page to fail")
		} catch {
			#expect(error is GraphQLTaskError)
		}
		let count = GraphQLStubProtocol.count(for: host)
		#expect(try await iterator.next() == nil)
		#expect(GraphQLStubProtocol.count(for: host) == count)
	}

	@Test("Cancelling the reader during a fetch ends the loop without an error", .timeLimit(.minutes(1)))
	@ConveyActor func cancellingDuringFetchEndsStream() async throws {
		let host = "hang.example"
		GraphQLStubProtocol.reset(host)
		let stream = PageTask(server: GraphQLTestServer(host: host), cursor: nil).pages()
		let reader = Task {
			var pages: [[Int]] = []
			for try await page in stream { pages.append(page) }
			return pages
		}
		let deadline = ContinuousClock.now + .seconds(20)
		while GraphQLStubProtocol.count(for: host) < 2, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
		#expect(GraphQLStubProtocol.count(for: host) == 2)
		reader.cancel()
		#expect(try await reader.value == [[1, 2]])
		#expect(GraphQLStubProtocol.count(for: host) == 2)
	}

	@Test("A reader cancelled before its first page gets nothing and sends nothing")
	@ConveyActor func cancelledReaderSendsNothing() async throws {
		let host = "precancelled.example"
		GraphQLStubProtocol.reset(host)
		let task = PageTask(server: GraphQLTestServer(host: host), cursor: nil)
		let reader = Task { @ConveyActor in
			withUnsafeCurrentTask { $0?.cancel() }
			var iterator = task.pages().makeAsyncIterator()
			return try await iterator.next()
		}
		#expect(try await reader.value == nil)
		try await Task.sleep(for: Self.eagerWindow)
		#expect(GraphQLStubProtocol.count(for: host) == 0)
	}
}
