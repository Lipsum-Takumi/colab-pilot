import Foundation
import Network

enum ColabMCPError: LocalizedError {
    case notConnected
    case listenerFailed(String)
    case rpcError(String)
    case cellExecutionError(String)
    case timeout(String)
    case disconnected

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "尚未连接到 Colab 浏览器会话"
        case .listenerFailed(let msg):
            return "本地握手端口启动失败：\(msg)"
        case .rpcError(let msg):
            return "Colab 通信错误：\(msg)"
        case .cellExecutionError(let msg):
            return "远端执行报错：\(msg)"
        case .timeout(let msg):
            return "等待超时：\(msg)"
        case .disconnected:
            return "Colab 页面连接已断开"
        }
    }
}

/// Native Swift implementation of Google's `colab-mcp` WebSocket server & MCP JSON-RPC client.
final class ColabMCPBridge: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.takumi.colabpilot.mcp", qos: .userInitiated)
    private var listener: NWListener?
    private var activeConnection: NWConnection?

    private(set) var port: UInt16 = 0
    private(set) var token: String = ColabMCPBridge.generateToken()
    private(set) var isMCPReady: Bool = false

    private var nextRequestId: Int = 1
    private var pendingRequests: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private let cellsLock = NSLock()
    private var managedCells: [String: String] = [:] // logical key -> Colab cellId

    var onConnectionChanged: (@Sendable (Bool) -> Void)?
    var onLog: (@Sendable (String) -> Void)?

    static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 18)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    func startServer() async throws -> UInt16 {
        if let existing = listener, port > 0, existing.state == .ready {
            return port
        }

        stopServer()
        token = Self.generateToken()

        let wsOptions = NWProtocolWebSocket.Options()
        wsOptions.autoReplyPing = true
        wsOptions.maximumMessageSize = 32 * 1024 * 1024
        wsOptions.setSubprotocols(["mcp"])

        let expectedToken = self.token
        wsOptions.setClientRequestHandler(queue) { subprotocols, headers in
            let origin = headers.first(where: { $0.name.lowercased() == "origin" })?.value.lowercased() ?? ""
            let allowedOrigins = [
                "https://colab.research.google.com",
                "https://colab.google.com",
                "http://localhost",
                "http://127.0.0.1"
            ]
            let originOK = origin.isEmpty || allowedOrigins.contains(where: { origin.hasPrefix($0) })
            if !originOK {
                return NWProtocolWebSocket.Response(status: .reject, subprotocol: nil, additionalHeaders: nil)
            }
            if let auth = headers.first(where: { $0.name.lowercased() == "authorization" })?.value {
                let parts = auth.split(separator: " ", maxSplits: 1)
                if parts.count == 2 && parts[0].lowercased() == "bearer" && String(parts[1]) != expectedToken {
                    return NWProtocolWebSocket.Response(status: .reject, subprotocol: nil, additionalHeaders: nil)
                }
            }
            let chosenProto = subprotocols.contains("mcp") ? "mcp" : subprotocols.first
            return NWProtocolWebSocket.Response(status: .accept, subprotocol: chosenProto, additionalHeaders: nil)
        }

        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

        let nwListener = try NWListener(using: params, on: .any)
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
                    if let p = nwListener.port?.rawValue, !gate.done {
                        gate.done = true
                        self.port = p
                        self.log("本地 MCP 握手监听已就绪 ws://localhost:\(p)")
                        cont.resume(returning: p)
                    }
                case .failed(let err):
                    if !gate.done {
                        gate.done = true
                        cont.resume(throwing: ColabMCPError.listenerFailed(err.localizedDescription))
                    }
                case .cancelled:
                    if !gate.done {
                        gate.done = true
                        cont.resume(throwing: ColabMCPError.listenerFailed("监听已取消"))
                    }
                default:
                    break
                }
            }

            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handleIncomingConnection(conn)
            }

            nwListener.start(queue: queue)
        }
    }

    func stopServer() {
        cellsLock.lock()
        managedCells.removeAll()
        cellsLock.unlock()

        queue.async { [weak self] in
            guard let self = self else { return }
            self.activeConnection?.cancel()
            self.activeConnection = nil
            self.listener?.cancel()
            self.listener = nil
            self.port = 0
            self.isMCPReady = false
            self.failAllPending(with: ColabMCPError.disconnected)
        }
        onConnectionChanged?(false)
    }

    func buildHandshakeURL(baseNotebookURL: String) -> URL? {
        let trimmed = baseNotebookURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = "https://colab.research.google.com/notebooks/empty.ipynb"
        let rawBase: String
        if trimmed.isEmpty {
            rawBase = fallback
        } else if let hashIdx = trimmed.firstIndex(of: "#") {
            rawBase = String(trimmed[..<hashIdx])
        } else {
            rawBase = trimmed
        }
        guard port > 0 else { return nil }
        let full = "\(rawBase)#mcpProxyToken=\(token)&mcpProxyPort=\(port)"
        return URL(string: full)
    }

    private func handleIncomingConnection(_ conn: NWConnection) {
        if let existing = activeConnection {
            log("检测到新的 Colab 页面连接，正在替换旧会话")
            existing.cancel()
            failAllPending(with: ColabMCPError.disconnected)
        }

        activeConnection = conn
        isMCPReady = false
        managedCells.removeAll()

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.log("Colab WebSocket 已连入，开始 MCP 协议握手…")
                self.receiveNextMessage(on: conn)
                Task {
                    await self.performMCPHandshake(on: conn)
                }
            case .failed(let err):
                self.log("Colab WebSocket 断开：\(err.localizedDescription)")
                self.handleDisconnect(for: conn)
            case .cancelled:
                self.handleDisconnect(for: conn)
            default:
                break
            }
        }

        conn.start(queue: queue)
    }

    private func handleDisconnect(for conn: NWConnection) {
        guard activeConnection === conn else { return }
        activeConnection = nil
        let wasReady = isMCPReady
        isMCPReady = false
        managedCells.removeAll()
        failAllPending(with: ColabMCPError.disconnected)
        if wasReady {
            onConnectionChanged?(false)
        }
    }

    private func failAllPending(with error: Error) {
        let copy = pendingRequests
        pendingRequests.removeAll()
        for (_, cont) in copy {
            cont.resume(throwing: error)
        }
    }

    private func performMCPHandshake(on conn: NWConnection) async {
        do {
            let initParams: [String: Any] = [
                "protocolVersion": "2024-11-05",
                "capabilities": [String: Any](),
                "clientInfo": [
                    "name": "ColabPilot",
                    "version": "1.0.0"
                ]
            ]
            _ = try await sendRequest(method: "initialize", params: initParams, timeoutSeconds: 15)
            try sendNotification(method: "notifications/initialized", params: [:])
            let toolsResp = try await sendRequest(method: "tools/list", params: [:], timeoutSeconds: 15)
            let toolNames: [String]
            if let tools = toolsResp["tools"] as? [[String: Any]] {
                toolNames = tools.compactMap { $0["name"] as? String }
            } else {
                toolNames = []
            }
            queue.async { [weak self] in
                guard let self = self, self.activeConnection === conn else { return }
                self.isMCPReady = true
                self.log("MCP 握手完成，已解锁工具：\(toolNames.joined(separator: ", "))")
                self.onConnectionChanged?(true)
            }
        } catch {
            log("MCP 握手失败：\(error.localizedDescription)")
        }
    }

    private func receiveNextMessage(on conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, _, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                self.handleIncomingFrame(data)
            }
            if let error = error {
                self.log("读取帧结束：\(error.localizedDescription)")
                self.handleDisconnect(for: conn)
                return
            }
            if self.activeConnection === conn {
                self.receiveNextMessage(on: conn)
            }
        }
    }

    private func handleIncomingFrame(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        guard let id = obj["id"] as? Int else {
            return
        }
        guard let cont = pendingRequests.removeValue(forKey: id) else {
            return
        }
        if let errObj = obj["error"] as? [String: Any] {
            let msg = (errObj["message"] as? String) ?? "未知 JSON-RPC 错误"
            cont.resume(throwing: ColabMCPError.rpcError(msg))
            return
        }
        let result = (obj["result"] as? [String: Any]) ?? [:]
        cont.resume(returning: result)
    }

    private func sendNotification(method: String, params: [String: Any]) throws {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
            "params": params
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        queue.async { [weak self] in
            guard let conn = self?.activeConnection else { return }
            let meta = NWProtocolWebSocket.Metadata(opcode: .text)
            let ctx = NWConnection.ContentContext(identifier: "mcp-notif", metadata: [meta])
            conn.send(content: data, contentContext: ctx, isComplete: true, completion: .contentProcessed({ _ in }))
        }
    }

    private func sendRequest(method: String, params: [String: Any], timeoutSeconds: TimeInterval = 150) async throws -> [String: Any] {
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[String: Any], Error>) in
            queue.async { [weak self] in
                guard let self = self, let conn = self.activeConnection else {
                    cont.resume(throwing: ColabMCPError.notConnected)
                    return
                }
                let reqId = self.nextRequestId
                self.nextRequestId += 1

                let payload: [String: Any] = [
                    "jsonrpc": "2.0",
                    "id": reqId,
                    "method": method,
                    "params": params
                ]
                guard let data = try? JSONSerialization.data(withJSONObject: payload) else {
                    cont.resume(throwing: ColabMCPError.rpcError("序列化请求失败"))
                    return
                }

                self.pendingRequests[reqId] = cont
                let meta = NWProtocolWebSocket.Metadata(opcode: .text)
                let ctx = NWConnection.ContentContext(identifier: "mcp-req-\(reqId)", metadata: [meta])
                conn.send(content: data, contentContext: ctx, isComplete: true, completion: .contentProcessed({ [weak self] err in
                    if let err = err {
                        self?.queue.async {
                            if let pending = self?.pendingRequests.removeValue(forKey: reqId) {
                                pending.resume(throwing: ColabMCPError.rpcError(err.localizedDescription))
                            }
                        }
                    }
                }))

                self.queue.asyncAfter(deadline: .now() + timeoutSeconds) { [weak self] in
                    if let pending = self?.pendingRequests.removeValue(forKey: reqId) {
                        pending.resume(throwing: ColabMCPError.timeout("\(method) 超过 \(Int(timeoutSeconds)) 秒未响应"))
                    }
                }
            }
        }
    }

    // MARK: - High-Level Notebook Cell Tools

    func callTool(name: String, arguments: [String: Any], timeoutSeconds: TimeInterval = 150) async throws -> String {
        guard isMCPReady else { throw ColabMCPError.notConnected }
        let res = try await sendRequest(
            method: "tools/call",
            params: [
                "name": name,
                "arguments": arguments
            ],
            timeoutSeconds: timeoutSeconds
        )
        let isError = (res["isError"] as? Bool) ?? false
        var combined = ""
        if let contentArr = res["content"] as? [[String: Any]] {
            combined = contentArr.compactMap { $0["text"] as? String }.joined(separator: "\n")
        }
        if isError {
            throw ColabMCPError.rpcError(combined.isEmpty ? "工具 \(name) 调用失败" : combined)
        }
        return combined
    }

    func cellCount() async throws -> Int {
        let raw = try await callTool(name: "get_cells", arguments: [:], timeoutSeconds: 30)
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cells = obj["cells"] as? [[String: Any]] else {
            return 0
        }
        return cells.count
    }

    /// Executes Python code in Colab, reusing a dedicated cell per logical `slotKey` so the notebook stays clean.
    func executePython(slotKey: String, code: String, timeoutSeconds: TimeInterval = 150) async throws -> String {
        let existingCellId: String? = cellsLock.withLock { managedCells[slotKey] }
        let targetCellId: String

        if let cellId = existingCellId {
            do {
                _ = try await callTool(
                    name: "update_cell",
                    arguments: ["cellId": cellId, "content": code],
                    timeoutSeconds: 30
                )
                targetCellId = cellId
            } catch {
                // Cell may have been deleted manually by user; allocate a new one
                targetCellId = try await allocateCell(slotKey: slotKey, code: code)
            }
        } else {
            targetCellId = try await allocateCell(slotKey: slotKey, code: code)
        }

        let execRaw = try await callTool(
            name: "run_code_cell",
            arguments: ["cellId": targetCellId],
            timeoutSeconds: timeoutSeconds
        )
        return try Self.extractCellOutput(from: execRaw)
    }

    private func allocateCell(slotKey: String, code: String) async throws -> String {
        let index = try await cellCount()
        let raw = try await callTool(
            name: "add_code_cell",
            arguments: [
                "cellIndex": index,
                "language": "python",
                "code": code
            ],
            timeoutSeconds: 30
        )
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newId = obj["newCellId"] as? String, !newId.isEmpty else {
            throw ColabMCPError.rpcError("新建代码单元未返回 cellId：\(raw)")
        }
        cellsLock.withLock {
            managedCells[slotKey] = newId
        }
        return newId
    }

    static func extractCellOutput(from rawJSON: String) throws -> String {
        guard let data = rawJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let outputs = obj["outputs"] as? [[String: Any]] else {
            return rawJSON
        }
        var chunks: [String] = []
        for out in outputs {
            let type = (out["output_type"] as? String) ?? ""
            if type == "error" {
                let ename = (out["ename"] as? String) ?? "Error"
                let evalue = (out["evalue"] as? String) ?? ""
                throw ColabMCPError.cellExecutionError("\(ename): \(evalue)")
            }
            if let textArr = out["text"] as? [String] {
                chunks.append(textArr.joined())
            } else if let textStr = out["text"] as? String {
                chunks.append(textStr)
            } else if let dataDict = out["data"] as? [String: Any] {
                if let plainArr = dataDict["text/plain"] as? [String] {
                    chunks.append(plainArr.joined())
                } else if let plainStr = dataDict["text/plain"] as? String {
                    chunks.append(plainStr)
                }
            }
        }
        return stripANSI(chunks.joined())
    }

    static func stripANSI(_ input: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "\\x1B(?:[@-Z\\\\-_]|\\[[0-?]*[ -/]*[@-~])") else {
            return input
        }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: "")
    }

    private func log(_ msg: String) {
        onLog?(msg)
    }
}
