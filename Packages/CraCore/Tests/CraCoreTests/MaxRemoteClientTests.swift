@testable import CraCore
import Foundation
import Testing

struct MaxRemoteClientTests {
    @Test func endpointAndChatRequest() throws {
        for (base, expected) in [
            ("https://api.example/", "https://api.example/v1/chat/completions"),
            ("https://api.example/tenant/v1///", "https://api.example/tenant/v1/chat/completions"),
            ("https://api.example/compat/chat/completions/", "https://api.example/compat/chat/completions"),
            ("http://localhost:1234/v1", "http://localhost:1234/v1/chat/completions"),
            ("http://127.0.0.1:11434", "http://127.0.0.1:11434/v1/chat/completions"),
            ("http://[::1]:8080/", "http://[::1]:8080/v1/chat/completions")
        ] {
            let client = try MaxRemoteClient(baseURL: base, model: " model-id ", apiKey: " test-key ")
            let request = try client.request(instructions: "rule", prompt: "next", history: [("Q", "A")], stream: true)
            #expect(request.url?.absoluteString == expected)
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
            #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
            #expect(!request.httpShouldHandleCookies)
            let data = try #require(request.httpBody)
            let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(body["model"] as? String == "model-id")
            #expect(body["stream"] as? Bool == true)
            let turns = try #require(body["messages"] as? [[String: String]])
            #expect(turns.compactMap { $0["role"] } == ["system", "user", "assistant", "user"])
            #expect(turns.compactMap { $0["content"] } == ["rule", "Q", "A", "next"])
        }
        let local = try MaxRemoteClient(baseURL: "http://localhost", model: "model", apiKey: "")
        let request = try local.request(instructions: "", prompt: "Q", history: [], stream: false)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        let data = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["stream"] as? Bool == false)
        #expect(body["messages"] as? [[String: String]] == [["role": "user", "content": "Q"]])
    }

    @Test func invalidSettingsRejectedBeforeRequest() {
        for base in ["", "invalid", "http://api.example", "http://localhost.example", "https://u:p@api.example",
                     "http://127.0.0.1@api.example", "https://host?key=secret", "https://host/#secret", "file:///tmp",
                     "https://host:65536", "https://host:0", "https:///path", "https://bad host"] {
            #expect(throws: MaxRemoteError.invalidConfiguration) {
                try MaxRemoteClient(baseURL: base, model: "m", apiKey: "")
            }
        }
        #expect(throws: MaxRemoteError.invalidConfiguration) {
            try MaxRemoteClient(baseURL: "https://example.com", model: " ", apiKey: "")
        }
        #expect(throws: MaxRemoteError.invalidConfiguration) {
            try MaxRemoteClient(baseURL: "https://example.com", model: "m", apiKey: "a\r\nX-Extra: hi")
        }
    }

    @MainActor @Test func streamedAndOrdinaryCompletions() async throws {
        let session = MaxRemoteClient.makeSession(protocolClass: MaxRemoteStub.self)
        defer { session.invalidateAndCancel() }
        #expect(session.configuration.urlCache == nil)
        #expect(session.configuration.httpCookieStorage == nil)
        #expect(session.configuration.urlCredentialStorage == nil)
        let ordinary = try client("ordinary", session)
        let answer = try await ordinary.complete(instructions: "sys", prompt: "hello")
        #expect(answer == "reply")
        var updates: [String] = []
        let streamed = try await client("stream", session).complete(instructions: "", prompt: "Q") { updates.append($0) }
        #expect(streamed == "你好")
        #expect(updates == ["你", "你好"])
        updates.removeAll()
        let fallback = try await ordinary.complete(instructions: "", prompt: "Q") { updates.append($0) }
        #expect(fallback == "reply")
        #expect(updates == ["reply"])
    }

    @Test func failuresDoNotExposeContent() async throws {
        let session = MaxRemoteClient.makeSession(protocolClass: MaxRemoteStub.self)
        defer { session.invalidateAndCancel() }
        let failures: [(String, MaxRemoteError)] = [
            ("redirect", .redirectBlocked), ("forbidden", .unauthorized), ("overflow", .contextOverflow),
            ("stream-error", .contextOverflow), ("quota", .httpStatus(429)), ("bad", .invalidResponse),
            ("empty", .invalidResponse), ("timeout", .timedOut), ("network", .connectionFailed),
            ("large", .responseTooLarge)
        ]
        for (path, expected) in failures {
            let api = try client(path, session)
            do {
                _ = try await api.complete(instructions: "", prompt: "secret-page") { _ in }
                Issue.record("Expected failure for \(path)")
            } catch let error as MaxRemoteError {
                #expect(error == expected)
                #expect(!error.localizedDescription.contains("secret"))
            }
        }
    }

    private func client(_ path: String, _ session: URLSession) throws -> MaxRemoteClient {
        try MaxRemoteClient(baseURL: "https://stub.invalid/\(path)", model: "test", apiKey: "secret-key", session: session)
    }
}

/// All responses are local, with no shared handler state between concurrent tests.
private final class MaxRemoteStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { return }
        var status = 200
        var headers = ["Content-Type": "application/json"]
        var body = #"{"error":{"message":"secret-page secret-key"}}"#
        switch url.pathComponents[1] {
        case "stream":
            headers["Content-Type"] = "text/event-stream"
            body = [
                ": keepalive", "", #"data: {"choices":[{"delta":{"role":"assistant"}}]}"#, "",
                #"data: {"choices":[{"delta":{"content":"你"}}]}"#, "",
                #"data:{"choices":[{"delta":{"content":"好"}}]}"#, "",
                #"data: {"choices":[]}"#, "", "data: [DONE]", "", "data: invalid"
            ].joined(separator: "\r\n")
        case "stream-error":
            body = "event: error\ndata: {\"error\":{\"code\":\"context_length_exceeded\"}}"
        case "overflow": status = 400; body = #"{"error":{"message":"maximum context length exceeded"}}"#
        case "forbidden": status = 403
        case "quota": status = 429
        case "bad": body = "secret-page"
        case "empty": body = "data: [DONE]\n\n"
        case "large": headers["Content-Length"] = "5000000"
        case "timeout", "network":
            let code: URLError.Code = url.pathComponents[1] == "timeout" ? .timedOut : .cannotConnectToHost
            client.urlProtocol(self, didFailWithError: URLError(code, userInfo: [NSLocalizedDescriptionKey: "secret-key"]))
            return
        case "redirect":
            status = 307
            headers["Location"] = "https://other.invalid/ordinary"
        default: body = "{\n\"choices\":[{\"message\":{\"content\":\"reply\"}}]\n}"
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for byte in body.utf8 { client.urlProtocol(self, didLoad: Data([byte])) }
        client.urlProtocolDidFinishLoading(self)
    }
}
