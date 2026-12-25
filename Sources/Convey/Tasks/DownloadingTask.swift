//
//  DownloadingTask.swift
//  Convey
//
//  Created by Ben Gottlieb on 7/19/25.
//

import Foundation
import TagAlong

@ConveyActor public protocol DownloadingTask<DownloadPayload>: Sendable {
	associatedtype DownloadPayload: Decodable & Sendable
	
	var configuration: TaskConfiguration? { get set }
	var path: String { get async }
	var url: URL { get async }
	var request: URLRequest { get async throws }
	var method: HTTPMethod { get }
	var decoder: JSONDecoder { get }
	var allowsConstrainedNetworkAccess: Bool? { get }
	var allowsExpensiveNetworkAccess: Bool? { get }
	var timeoutIntervalForRequest: TimeInterval? { get }
	var timeoutIntervalForResource: TimeInterval? { get }
	var headers: Headers { get async throws }
	var redactedHeaders: Set<String> { get }
	var queryParameters: (any TaskQueryParameters)? { get async }
	var requestID: String? { get }
	var server: ConveyServerable { get }
	var acceptType: String { get }
	var throwingStatusCategories: [Int] { get }
	/// When a connection drops after a request was sent but before any answer
	/// arrives, the system silently sends it again and returns only the second
	/// answer. Return false (the default is true) for a request that consumes
	/// something on the server, where the first answer would be lost unnoticed:
	/// the fetch then throws `URLError(.networkConnectionLost)` instead.
	/// Event streams are not covered.
	var allowsSystemResend: Bool { get }
	/// Return a delay to retry after `error`, or nil to give up (the
	/// default). Consulted for transport errors and for throwing HTTP
	/// statuses (an `HTTPErrorType` carrying the status code and body —
	/// check it to retry, say, 429/5xx but not 404). `count` starts at 1
	/// and increments per retry; the final error is surfaced when nil.
	func retryInterval(afterError error: any Error, count: Int) -> TimeInterval?
	/// Returns an operation-level error carried by an otherwise successful HTTP
	/// response. Convey uses this only to consult `retryInterval`; the response
	/// still proceeds through normal decoding when the task declines to retry.
	func operationError(response: URLResponse, data: Data) throws -> (any Error)?

	func willSendRequest(request: URLRequest) async throws
	/// Returns the final request that Convey will transmit. The labeled legacy
	/// hook is invoked by the default implementation for source compatibility.
	func willSendRequest(_ request: URLRequest) async throws -> URLRequest
	func didReceiveResponse(response: URLResponse, data: Data) async throws
	func didFail(with error: any Error) async
	func didFinish(with response: ServerResponse<DownloadPayload>) async
	var echoStyle: TaskEchoStyle { get }
	func echoStyle(for data: Data?) -> TaskEchoStyle
	/// A task-specific console representation of its request body. Returning nil
	/// preserves Convey's standard byte-oriented echo output.
	func formattedRequestEcho(responseData: Data?) -> String?
	var tags: TagCollection? { get }
}

public protocol DataDownloadingTask: DownloadingTask where DownloadPayload == Data { }
public protocol IgnoredResultsTask: DownloadingTask where DownloadPayload == Data { }

public protocol UploadingTask<UploadPayload>: DownloadingTask {
	associatedtype UploadPayload: Encodable & Sendable
	var uploadPayload: UploadPayload? { get }
	var uploadData: Data? { get async throws }
	var encoder: JSONEncoder { get }
	var gzip: Bool { get }
	var contentType: String? { get }
}

public protocol DataUploadingTask: UploadingTask where UploadPayload == Data, DownloadPayload == Data {
}

public extension DownloadingTask {
	var server: ConveyServerable { ConveyServer.default }
	var url: URL { get async { await server.url(for: self) }}
	var method: HTTPMethod { .get }
	var path: String { "" }
	var decoder: JSONDecoder { server.defaultDecoder }
	var allowsConstrainedNetworkAccess: Bool? { nil }
	var allowsExpensiveNetworkAccess: Bool? { nil }
	var timeoutIntervalForRequest: TimeInterval? { server.configuration.defaultTimeout }
	var timeoutIntervalForResource: TimeInterval? { nil }
	var headers: Headers { get async throws { [] }}
	var redactedHeaders: Set<String> { [] }
	var queryParameters: (any TaskQueryParameters)? { nil }
	var requestID: String? { nil }
	var allowsSystemResend: Bool { true }
	var tags: TagCollection? { nil }
	func retryInterval(afterError error: any Error, count: Int) -> TimeInterval? { nil }
	func operationError(response: URLResponse, data: Data) throws -> (any Error)? { nil }
	var throwingStatusCategories: [Int] { configuration?.throwingStatusCategories ?? server.configuration.throwingStatusCategories }
	
	func willSendRequest(request: URLRequest) async throws { }
	func willSendRequest(_ request: URLRequest) async throws -> URLRequest {
		try await willSendRequest(request: request)
		return request
	}
	func didReceiveResponse(response: URLResponse, data: Data) async throws { }
	func didFail(with error: any Error) async { }
	func didFinish(with response: ServerResponse<DownloadPayload>) async { }
	func formattedRequestEcho(responseData: Data?) -> String? { nil }
	
	var acceptType: String { "*/*" }
	var allRedactedHeaderNames: Set<String> {
		server.configuration.redactedHeaders
			.union(configuration?.redactedHeaders ?? [])
			.union(redactedHeaders)
	}
	var allTags: [Tag]? {
		let all = (tags?.tags ?? []) + (configuration?.tags?.tags ?? [])
		return all.isEmpty ? nil : all
	}
}
