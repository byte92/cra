import Foundation

/// No server text or transport details in errors. Either can contain the URL, credentials or page text.
public enum MaxRemoteError: Error, Equatable, Sendable, LocalizedError {
    case invalidConfiguration, unauthorized, contextOverflow, redirectBlocked
    case timedOut, connectionFailed, invalidResponse, responseTooLarge
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration: return "Enter a valid HTTPS base URL and model. HTTP is only allowed on localhost."
        case .unauthorized: return "Access denied. Check your API key and model permissions."
        case .contextOverflow: return "The input exceeds this model’s context window."
        case .redirectBlocked: return "Redirect blocked. Use the final API endpoint directly."
        case .timedOut: return "The model took too long to respond."
        case .connectionFailed: return "Could not connect to the model. Check the endpoint and your connection."
        case .invalidResponse: return "The model returned an empty or invalid Chat Completions response."
        case .responseTooLarge: return "The response exceeded the size limit."
        case .httpStatus(404): return "Endpoint or model not found. Check the base URL and model name."
        case .httpStatus(429): return "Rate limit or quota reached. Check your API plan or try again later."
        case .httpStatus(let code): return "The model request failed (HTTP \(code))."
        }
    }

    fileprivate static func serviceError(_ body: Data, status: Int? = nil) -> Self {
        let message = String(decoding: body.prefix(16_384), as: UTF8.self).lowercased()
        if status == nil || status == 400 || status == 422 {
            if ["context_length_exceeded", "context length", "context window", "too many tokens",
                "prompt is too long", "input is too long", "prompt_too_long", "context size"].contains(where: message.contains) {
                return .contextOverflow
            }
        }
        if message.contains("invalid_api_key") { return .unauthorized }
        return status.map(Self.httpStatus) ?? .invalidResponse
    }
}

private final class MaxNoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// An explicit OpenAI-compatible endpoint. The request never shares the browser's cookies or credentials.
public struct MaxRemoteClient: Sendable, Equatable {
    private let endpoint: URL
    private let model: String
    private let apiKey: String
    private let session: URLSession
    private static let sharedSession = makeSession()
    private static let responseLimit = 2 * 1024 * 1024

    static func makeSession(protocolClass: URLProtocol.Type? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 120
        if let protocolClass { config.protocolClasses = [protocolClass] }
        return URLSession(configuration: config, delegate: MaxNoRedirect(), delegateQueue: nil)
    }

    public init(baseURL: String, model: String, apiKey: String) throws {
        try self.init(baseURL: baseURL, model: model, apiKey: apiKey, session: Self.sharedSession)
    }

    init(baseURL: String, model: String, apiKey: String, session: URLSession) throws {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters) == nil,
              key.utf8.allSatisfy({ (33...126).contains($0) }),
              var parts = URLComponents(string: base, encodingInvalidCharacters: false),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let host = parts.host?.lowercased(), !host.isEmpty, let scheme = parts.scheme?.lowercased(),
              (1...65535).contains(parts.port ?? 1),
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host))
        else { throw MaxRemoteError.invalidConfiguration }

        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        if path.isEmpty { path = "/v1" }
        if !path.hasSuffix("/chat/completions") { path += "/chat/completions" }
        parts.percentEncodedPath = path
        guard let url = parts.url else { throw MaxRemoteError.invalidConfiguration }
        endpoint = url
        self.model = name
        self.apiKey = key
        self.session = session
    }

    func request(instructions: String, prompt: String, history: [(String, String)], stream: Bool) throws -> URLRequest {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(stream ? "text/event-stream" : "application/json", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        var messages = [[String: String]]()
        if !instructions.isEmpty { messages.append(["role": "system", "content": instructions]) }
        for (question, answer) in history {
            messages.append(["role": "user", "content": question])
            messages.append(["role": "assistant", "content": answer])
        }
        messages.append(["role": "user", "content": prompt])
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "stream": stream, "messages": messages])
        return request
    }

    /// The settings editor tests the draft without reading or sending any browsing data.
    public func testConnection() async throws {
        _ = try await complete(instructions: "", prompt: "Reply with OK.")
    }

    public func complete(instructions: String, prompt: String, history: [(String, String)] = [],
                         onPartial: (@MainActor @Sendable (String) -> Void)? = nil) async throws -> String {
        do {
            try Task.checkCancellation()
            let request = try request(instructions: instructions, prompt: prompt, history: history, stream: onPartial != nil)
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { throw MaxRemoteError.invalidResponse }
            switch http.statusCode {
            case 200..<300: break
            case 300..<400: throw MaxRemoteError.redirectBlocked
            case 401, 403: throw MaxRemoteError.unauthorized
            case 413: throw MaxRemoteError.contextOverflow
            default:
                var body = Data()
                for try await byte in bytes {
                    body.append(byte)
                    if body.count == 16_384 { break }
                }
                throw MaxRemoteError.serviceError(body, status: http.statusCode)
            }
            guard response.expectedContentLength <= Self.responseLimit else { throw MaxRemoteError.responseTooLarge }
            // Some compatible endpoints ignore stream=true and/or send the wrong Content-Type.
            var reply = Reply()
            var received = 0
            for try await byte in bytes {
                received += 1
                guard received <= Self.responseLimit else { throw MaxRemoteError.responseTooLarge }
                if try reply.append(byte), let onPartial {
                    try Task.checkCancellation()
                    await onPartial(reply.text)
                }
                if reply.done { break }
            }
            try Task.checkCancellation()
            if try reply.flush(), let onPartial { await onPartial(reply.text) }
            guard !reply.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw MaxRemoteError.invalidResponse
            }
            return reply.text
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            if let error = error as? MaxRemoteError { throw error }
            switch (error as? URLError)?.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw MaxRemoteError.timedOut
            default: throw MaxRemoteError.connectionFailed
            }
        }
    }

    /// Preserve UTF-8 across transport boundaries. A JSON body is decoded once, SSE one data line at a time.
    private struct Reply {
        var text = ""
        var done = false
        private var isJSON: Bool?
        private var buffer = Data()
        private var errorEvent = false

        mutating func append(_ byte: UInt8) throws -> Bool {
            if isJSON == nil {
                if byte == 32 || byte == 9 || byte == 10 || byte == 13 { return false }
                isJSON = byte == 123 // {
            }
            if isJSON == false, byte == 10 || byte == 13 { return try flush() }
            buffer.append(byte)
            return false
        }

        mutating func flush() throws -> Bool {
            guard !buffer.isEmpty else { return false }
            defer { buffer.removeAll(keepingCapacity: true) }
            let payload: Data
            if isJSON == true {
                payload = buffer
            } else {
                let line = String(decoding: buffer, as: UTF8.self)
                if line.hasPrefix("event:") { errorEvent = line.dropFirst(6).trimmingCharacters(in: .whitespaces) == "error" }
                guard line.hasPrefix("data:") else { return false }
                let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if data == "[DONE]" { done = true; return false }
                guard !data.isEmpty else { return false }
                payload = Data(data.utf8)
            }
            if errorEvent { throw MaxRemoteError.serviceError(payload) }
            guard let root = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] else {
                throw MaxRemoteError.invalidResponse
            }
            if let error = root["error"], !(error is NSNull) { throw MaxRemoteError.serviceError(payload) }
            guard let choices = root["choices"] as? [[String: Any]], let choice = choices.first else { return false }
            let message = (choice["delta"] ?? choice["message"]) as? [String: Any]
            let part: String
            if let content = message?["content"] as? String {
                part = content
            } else if let blocks = message?["content"] as? [[String: Any]] {
                part = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
            } else {
                return false // Role, reasoning, and final usage chunks don't carry answer text.
            }
            text += part
            return !part.isEmpty
        }
    }
}
