public import Foundation

/// Sends one HTTP request. A seam so the AI features can be tested without a network.
public protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Like `send`, for a reply that arrives as a stream of events. Reading it as it arrives keeps a long reply from
    /// timing out while the connection is quiet. Returns the whole stream once it ends.
    func stream(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPClient: HTTPClient {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    public func stream(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var lines: [String] = []
        for try await line in bytes.lines { lines.append(line) }
        return (Data(lines.joined(separator: "\n").utf8), http)
    }
}
