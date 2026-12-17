import Foundation
import Network

/// Local fixed-port OpenAI & Ollama compatible reverse proxy (`http://127.0.0.1:11435`).
/// Keeps local clients (Cherry Studio, Cursor, scripts, and internal chat) pointed at one unchanging URL
/// even when Colab sessions or Cloudflare temporary tunnels rotate.
final class LocalGatewayServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.takumi.colabpilot.gateway", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listener: NWListener?

    private(set) var listeningPort: UInt16 = 0
    private var upstreamBaseURLString: String = ""
    private var activeModelTag: String = ""
    private var activeGPUName: String = ""
    private var mcpConnectedFlag: Bool = false
    private var isDeployingFlag: Bool = false
    private var isStoppingFlag: Bool = false
    private var runtimeReleasedFlag: Bool = false

    var onLog: (@Sendable (String) -> Void)?
    var onStopRequested: (@Sendable (_ releaseRuntime: Bool) async -> [String: Any])?
    var onConnectRequested: (@Sendable (_ notebookURL: String?) async -> [String: Any])?

    func updatePilotStatus(mcpConnected: Bool, isDeploying: Bool, isStopping: Bool, runtimeReleased: Bool) {
        stateLock.lock()
        mcpConnectedFlag = mcpConnected
        isDeployingFlag = isDeploying
        isStoppingFlag = isStopping
        runtimeReleasedFlag = runtimeReleased
        stateLock.unlock()
    }

    func updateUpstream(tunnelURL: String, modelTag: String, gpuName: String) {
        let cleanURL = tunnelURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        stateLock.lock()
        upstreamBaseURLString = cleanURL
        activeModelTag = modelTag
        activeGPUName = gpuName
        stateLock.unlock()
    }

    func currentSnapshot() -> (upstream: String, model: String, gpu: String) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (upstreamBaseURLString, activeModelTag, activeGPUName)
    }

    func start(port: UInt16 = 11435) async throws -> UInt16 {
        if let existing = listener, listeningPort == port, existing.state == .ready {
            return listeningPort
        }
        stop()

        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw ColabMCPError.listenerFailed("无效端口号 \(port)")
        }
        let nwListener = try NWListener(using: params, on: nwPort)
        self.listener = nwListener

        final class OnceGate: @unchecked Sendable {
            var done = false
        }
        let gate = OnceGate()

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            nwListener.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    if !gate.done {
                        gate.done = true
                        self.listeningPort = port
                        self.onLog?("本机固定 API 网关已启动 http://127.0.0.1:\(port)/v1")
                        cont.resume(returning: port)
                    }
                case .failed(let err):
                    if !gate.done {
                        gate.done = true
                        cont.resume(throwing: ColabMCPError.listenerFailed("端口 \(port) 启动失败：\(err.localizedDescription)"))
                    }
                case .cancelled:
                    if !gate.done {
                        gate.done = true
                        cont.resume(throwing: ColabMCPError.listenerFailed("网关监听已取消"))
                    }
                default:
                    break
                }
            }

            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handleClient(conn)
            }

            nwListener.start(queue: queue)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
            self?.listeningPort = 0
        }
    }

    private func handleClient(_ conn: NWConnection) {
        conn.start(queue: queue)
        readHTTPRequest(from: conn, accumulated: Data())
    }

    private func readHTTPRequest(from conn: NWConnection, accumulated: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            guard let self = self else {
                conn.cancel()
                return
            }
            var buffer = accumulated
            if let chunk = chunk {
                buffer.append(chunk)
            }

            if let parsed = Self.tryParseHTTPRequest(from: buffer) {
                self.dispatchRequest(parsed, over: conn)
                return
            }

            if isComplete || error != nil || buffer.count > 16 * 1024 * 1024 {
                conn.cancel()
                return
            }

            self.readHTTPRequest(from: conn, accumulated: buffer)
        }
    }

    struct ParsedHTTPRequest {
        let method: String
        let pathAndQuery: String
        let headers: [String: String]
        let body: Data
    }

    static func tryParseHTTPRequest(from data: Data) -> ParsedHTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerRange = data.range(of: separator) else {
            return nil
        }
        let headerData = data.subdata(in: 0..<headerRange.lowerBound)
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return nil
        }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let pathAndQuery = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = val
            }
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = headerRange.upperBound
        let availableBody = data.count - bodyStart
        guard availableBody >= contentLength else {
            return nil // Need more body bytes
        }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))
        return ParsedHTTPRequest(method: method, pathAndQuery: pathAndQuery, headers: headers, body: body)
    }

    private func dispatchRequest(_ req: ParsedHTTPRequest, over conn: NWConnection) {
        if req.method == "OPTIONS" {
            let resp = [
                "HTTP/1.1 204 No Content",
                "Access-Control-Allow-Origin: *",
                "Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS",
                "Access-Control-Allow-Headers: Authorization, Content-Type, Accept, Origin, X-Requested-With, Openai-Beta",
                "Access-Control-Max-Age: 86400",
                "Content-Length: 0",
                "Connection: close",
                "\r\n"
            ].joined(separator: "\r\n")
            sendAndClose(Data(resp.utf8), over: conn)
            return
        }

        if req.pathAndQuery == "/health" || req.pathAndQuery == "/" {
            stateLock.lock()
            let dict: [String: Any] = [
                "ok": true,
                "gateway": "ColabPilot",
                "port": Int(listeningPort),
                "connected": !upstreamBaseURLString.isEmpty,
                "mcpConnected": mcpConnectedFlag,
                "isDeploying": isDeployingFlag,
                "isStopping": isStoppingFlag,
                "runtimeReleased": runtimeReleasedFlag,
                "upstream": upstreamBaseURLString,
                "model": activeModelTag,
                "gpu": activeGPUName
            ]
            stateLock.unlock()
            let json = (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{}".utf8)
            sendJSONResponse(status: "200 OK", body: json, over: conn)
            return
        }

        if req.pathAndQuery == "/pilot/stop" || req.pathAndQuery == "/pilot/connect" {
            guard req.method == "POST" else {
                let json = Data(#"{"ok":false,"error":"Method Not Allowed"}"#.utf8)
                sendJSONResponse(status: "405 Method Not Allowed", body: json, allowCORS: false, over: conn)
                return
            }
            // Reject any browser-originated request to prevent cross-site CSRF against loopback
            if let origin = req.headers["origin"], !origin.isEmpty {
                let json = Data(#"{"ok":false,"error":"Forbidden cross-origin control request"}"#.utf8)
                sendJSONResponse(status: "403 Forbidden", body: json, allowCORS: false, over: conn)
                return
            }
            if let fetchSite = req.headers["sec-fetch-site"], fetchSite.lowercased() != "none" {
                let json = Data(#"{"ok":false,"error":"Forbidden browser fetch request"}"#.utf8)
                sendJSONResponse(status: "403 Forbidden", body: json, allowCORS: false, over: conn)
                return
            }

            let bodyDict = (try? JSONSerialization.jsonObject(with: req.body) as? [String: Any]) ?? [:]
            if req.pathAndQuery == "/pilot/stop" {
                let releaseRuntime = (bodyDict["releaseRuntime"] as? Bool) ?? true
                let handler = onStopRequested
                Task {
                    let result = await handler?(releaseRuntime) ?? ["ok": false, "error": "Stop handler unavailable"]
                    let json = (try? JSONSerialization.data(withJSONObject: result)) ?? Data("{}".utf8)
                    self.queue.async {
                        self.sendJSONResponse(status: "200 OK", body: json, allowCORS: false, over: conn)
                    }
                }
                return
            } else {
                let notebookURL = bodyDict["notebookURL"] as? String
                let handler = onConnectRequested
                Task {
                    let result = await handler?(notebookURL) ?? ["ok": false, "error": "Connect handler unavailable"]
                    let json = (try? JSONSerialization.data(withJSONObject: result)) ?? Data("{}".utf8)
                    self.queue.async {
                        self.sendJSONResponse(status: "200 OK", body: json, allowCORS: false, over: conn)
                    }
                }
                return
            }
        }

        let snap = currentSnapshot()
        guard !snap.upstream.isEmpty, let targetURL = URL(string: snap.upstream + req.pathAndQuery) else {
            let errObj: [String: Any] = [
                "error": [
                    "message": "本机网关已就绪，但当前尚未建立活跃的 Colab 算力隧道，请先在 Colab Pilot 向导中完成连接与部署",
                    "type": "gateway_not_connected"
                ]
            ]
            let json = (try? JSONSerialization.data(withJSONObject: errObj)) ?? Data("{}".utf8)
            sendJSONResponse(status: "503 Service Unavailable", body: json, over: conn)
            return
        }

        var urlReq = URLRequest(url: targetURL)
        urlReq.httpMethod = req.method
        urlReq.timeoutInterval = 300
        if let ct = req.headers["content-type"] {
            urlReq.setValue(ct, forHTTPHeaderField: "Content-Type")
        }
        if let accept = req.headers["accept"] {
            urlReq.setValue(accept, forHTTPHeaderField: "Accept")
        }
        if !req.body.isEmpty {
            urlReq.httpBody = req.body
        }

        let delegate = StreamingProxyDelegate(clientConnection: conn, queue: queue)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 900
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        delegate.owningSession = session
        session.dataTask(with: urlReq).resume()
    }

    private func sendJSONResponse(status: String, body: Data, allowCORS: Bool = true, over conn: NWConnection) {
        var lines = [
            "HTTP/1.1 \(status)",
            "Content-Type: application/json; charset=utf-8"
        ]
        if allowCORS {
            lines.append("Access-Control-Allow-Origin: *")
        }
        lines.append(contentsOf: [
            "Content-Length: \(body.count)",
            "Connection: close",
            "\r\n"
        ])
        let header = lines.joined(separator: "\r\n")
        var payload = Data(header.utf8)
        payload.append(body)
        sendAndClose(payload, over: conn)
    }

    private func sendAndClose(_ data: Data, over conn: NWConnection) {
        conn.send(content: data, isComplete: true, completion: .contentProcessed({ _ in
            conn.cancel()
        }))
    }
}

private final class StreamingProxyDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let clientConnection: NWConnection
    let queue: DispatchQueue
    var owningSession: URLSession?
    private var wroteHeaders = false

    init(clientConnection: NWConnection, queue: DispatchQueue) {
        self.clientConnection = clientConnection
        self.queue = queue
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let http = response as? HTTPURLResponse
        let code = http?.statusCode ?? 200
        let reason = HTTPURLResponse.localizedString(forStatusCode: code).capitalized
        let contentType = http?.value(forHTTPHeaderField: "Content-Type") ?? "application/json"

        let head = [
            "HTTP/1.1 \(code) \(reason)",
            "Content-Type: \(contentType)",
            "Access-Control-Allow-Origin: *",
            "Access-Control-Allow-Headers: *",
            "Cache-Control: no-cache",
            "X-Accel-Buffering: no",
            "Connection: close",
            "\r\n"
        ].joined(separator: "\r\n")

        wroteHeaders = true
        clientConnection.send(content: Data(head.utf8), isComplete: false, completion: .contentProcessed({ _ in }))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }
        clientConnection.send(content: data, isComplete: false, completion: .contentProcessed({ [weak self] err in
            if err != nil {
                dataTask.cancel()
                self?.clientConnection.cancel()
            }
        }))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error, !wroteHeaders {
            let body = Data(#"{"error":{"message":"上游 Colab 隧道请求失败：\#(error.localizedDescription.replacingOccurrences(of: "\"", with: "'"))"}}"#.utf8)
            let head = [
                "HTTP/1.1 502 Bad Gateway",
                "Content-Type: application/json; charset=utf-8",
                "Access-Control-Allow-Origin: *",
                "Content-Length: \(body.count)",
                "Connection: close",
                "\r\n"
            ].joined(separator: "\r\n")
            var pkt = Data(head.utf8)
            pkt.append(body)
            clientConnection.send(content: pkt, isComplete: true, completion: .contentProcessed({ [weak self] _ in
                self?.clientConnection.cancel()
            }))
        } else {
            clientConnection.send(content: nil, isComplete: true, completion: .contentProcessed({ [weak self] _ in
                self?.clientConnection.cancel()
            }))
        }
        owningSession?.finishTasksAndInvalidate()
        owningSession = nil
    }
}
