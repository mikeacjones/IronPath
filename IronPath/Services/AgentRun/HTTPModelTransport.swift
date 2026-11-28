import Foundation

/// The production `ModelTransport`: builds the URLRequest, applies the per-request
/// timeout, logs every exchange with the key redacted, and maps HTTP failures to
/// `TransportError`. What the JSON looks like is the `WireFormat`'s business.
///
/// In DEBUG builds only, the environment variable `IRONPATH_AI_BASE_URL`
/// (for example `http://127.0.0.1:8765`) replaces the scheme, host and port of the
/// endpoint and keeps its path, so a simulator run can talk to a local stand-in
/// server. Release builds ignore the variable.
nonisolated struct HTTPModelTransport: ModelTransport {
    static let baseURLOverrideVariable = "IRONPATH_AI_BASE_URL"

    let format: any WireFormat
    let session: URLSession
    let log: @Sendable (APILogEntry) -> Void

    init(
        format: any WireFormat,
        session: URLSession = .shared,
        log: @escaping @Sendable (APILogEntry) -> Void
    ) {
        self.format = format
        self.session = session
        self.log = log
    }

    /// `endpoint` with its scheme, host and port taken from `IRONPATH_AI_BASE_URL` in
    /// `environment`. Returns `endpoint` unchanged in release builds or when the variable
    /// is absent or not a URL with a host.
    static func endpoint(_ endpoint: URL, overriddenBy environment: [String: String]) -> URL {
        #if DEBUG
        guard let text = environment[baseURLOverrideVariable],
              let base = URLComponents(string: text),
              base.host != nil,
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            return endpoint
        }
        components.scheme = base.scheme
        components.host = base.host
        components.port = base.port
        return components.url ?? endpoint
        #else
        return endpoint
        #endif
    }

    func send(_ request: ModelRequest) async throws -> ModelReply {
        guard !request.apiKey.isEmpty else {
            throw TransportError.notConfigured
        }

        let url = Self.endpoint(format.endpoint, overriddenBy: ProcessInfo.processInfo.environment)

        let bodyData: Data
        do {
            bodyData = try format.body(for: request)
        } catch {
            throw TransportError.malformedReply("Could not encode the request")
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = bodyData
        urlRequest.timeoutInterval = Self.seconds(request.timeout)
        for (name, value) in format.headers(apiKey: request.apiKey) {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        let redactedHeaders = format.headers(apiKey: "[REDACTED]")
        let requestText = String(data: bodyData, encoding: .utf8) ?? ""
        let started = Date()

        func record(status: Int? = nil, body: String? = nil, error: String? = nil) {
            log(APILogEntry(
                endpoint: url.absoluteString,
                method: "POST",
                requestHeaders: redactedHeaders,
                requestBody: requestText,
                responseStatusCode: status,
                responseBody: body,
                error: error,
                duration: Date().timeIntervalSince(started)
            ))
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let error as URLError where error.code == .cancelled {
            record(error: "Cancelled")
            throw CancellationError()
        } catch let error as URLError where error.code == .timedOut {
            record(error: "Timed out")
            throw TransportError.timedOut
        } catch is CancellationError {
            record(error: "Cancelled")
            throw CancellationError()
        } catch {
            record(error: error.localizedDescription)
            throw TransportError.unreachable(error.localizedDescription)
        }

        let responseText = String(data: data, encoding: .utf8) ?? ""

        guard let http = response as? HTTPURLResponse else {
            record(body: responseText, error: "Invalid response type")
            throw TransportError.malformedReply("Response was not HTTP")
        }

        guard http.statusCode == 200 else {
            record(status: http.statusCode, body: responseText, error: "HTTP \(http.statusCode)")
            if http.statusCode == 429 {
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                    .flatMap { Double($0) }
                    .map { Duration.seconds($0) }
                throw TransportError.rateLimited(retryAfter: retryAfter)
            }
            throw TransportError.rejected(status: http.statusCode, message: format.errorMessage(from: data))
        }

        do {
            let reply = try format.reply(from: data)
            record(status: 200, body: responseText)
            return reply
        } catch let error as TransportError {
            record(status: 200, body: responseText, error: "Unreadable reply")
            throw error
        }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
