import Darwin
import Foundation

/// Native Swift unit test runner (`AIStudio --unit-tests`) covering all Swift-side
/// post-QA remediation fixes in an isolated temporary directory without touching
/// canonical state or requiring Xcode/XCTest.
@MainActor
enum RemediationUnitTests {
    private final class SyncBox<U>: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<U, Error>?
        func set(_ r: Result<U, Error>) {
            lock.withLock { result = r }
        }
        func get() -> Result<U, Error>? {
            lock.withLock { result }
        }
    }
    private static var passed = 0
    private static var failed = 0

    private static func check(_ name: String, _ cond: Bool, _ detail: String = "") {
        if cond {
            passed += 1
            print("PASS  \(name)\(detail.isEmpty ? "" : " (\(detail))")")
        } else {
            failed += 1
            print("FAIL  \(name)\(detail.isEmpty ? "" : " (\(detail))")")
        }
    }

    static func runAndExit() -> Never {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("aistudio-swift-tests-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // 1. BUG-0005 & BUG-0003: MCPRegistry round-trip, dir 0o700, file 0o600, approval default, unsafe command block
        let regFile = tmp.appendingPathComponent("mcp_dir/mcp_servers.json")
        let reg = MCPRegistry(file: regFile)
        var blockedUnsafe = false
        do {
            _ = try reg.add(name: "evil", command: "/bin/sh; rm -rf /", args: [])
        } catch {
            blockedUnsafe = true
        }
        check("SWIFT-1a. MCPRegistry rejects shell metacharacters in command", blockedUnsafe)

        do {
            let srv = try reg.add(name: "test_srv", command: "/usr/bin/python3", args: ["-V"])
            let dirAttrs = try FileManager.default.attributesOfItem(atPath: regFile.deletingLastPathComponent().path)
            let fileAttrs = try FileManager.default.attributesOfItem(atPath: regFile.path)
            let dirPerm = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
            let filePerm = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
            let reloaded = MCPRegistry(file: regFile)
            check(
                "SWIFT-1b. MCPRegistry saveLocked sets dir 0o700 and file 0o600 + persists",
                (dirPerm & 0o777) == 0o700 && (filePerm & 0o777) == 0o600 && reloaded.list().count == 1,
                String(format: "dir=0o%o file=0o%o", dirPerm & 0o777, filePerm & 0o777)
            )
            check(
                "SWIFT-1c. MCPRegistry defaults new server approved=false and excludes from enabled()",
                srv.approved == false && reg.enabled().isEmpty
            )
            try reg.setApproved(srv.id, true)
            check("SWIFT-1d. MCPRegistry includes server in enabled() after explicit approval", reg.enabled().count == 1)

            // Verify setApproved rolls back in-memory state if persistence fails
            let failFile = tmp.appendingPathComponent("mcp_fail_dir/mcp_servers.json")
            let failReg = MCPRegistry(file: failFile)
            let failSrv = try failReg.add(name: "rollback_srv", command: "/usr/bin/python3", args: [])
            try FileManager.default.removeItem(at: failFile)
            try FileManager.default.createDirectory(at: failFile.appendingPathComponent("blocker"), withIntermediateDirectories: true)
            var threwOnSaveFail = false
            do {
                try failReg.setApproved(failSrv.id, true)
            } catch {
                threwOnSaveFail = true
            }
            let stillUnapproved = failReg.list().first(where: { $0.id == failSrv.id })?.approved == false
            check(
                "SWIFT-1e. MCPRegistry.setApproved rolls back in-memory state on save failure",
                threwOnSaveFail && stillUnapproved && failReg.lastSaveError != nil
            )
        } catch {
            check("SWIFT-1b..1e. MCPRegistry round-trip", false, error.localizedDescription)
        }

        // 2. BUG-0003 & BUG-0006: Qualified name parsing with underscores & secret redaction
        let parsed = MCPToolBridge.parseQualifiedName("mcp__my_local_server__read_file")
        check(
            "SWIFT-2a. MCPToolBridge parses server names containing underscores",
            parsed?.server == "my_local_server" && parsed?.tool == "read_file"
        )
        let redacted = MCPToolBridge.redactArgs(["query": .string("hello"), "api_key": .string("sk-secret-123"), "authToken": .string("tok")])
        check(
            "SWIFT-2b. MCPToolBridge redacts sensitive argument keys",
            redacted["query"]?.contains("hello") == true && redacted["api_key"] == "[REDACTED]" && redacted["authToken"] == "[REDACTED]"
        )

        // 3. BUG-0004 & BUG-0006: ChatToolRegistry mcp__* validation & strict path safety
        let spec = MCPToolSpec(
            serverID: "s1",
            serverName: "local_tools",
            toolName: "echo",
            description: "Echo tool",
            inputSchema: ["type": .string("object"), "required": .array([.string("msg")])]
        )
        let validMCP = ChatToolRegistry.validate(
            callName: spec.qualifiedName,
            rawArguments: #"{"msg":"hi"}"#,
            allowed: [spec.qualifiedName],
            mcpSpecs: [spec]
        )
        let missingReqMCP = ChatToolRegistry.validate(
            callName: spec.qualifiedName,
            rawArguments: #"{}"#,
            allowed: [spec.qualifiedName],
            mcpSpecs: [spec]
        )
        let unregMCP = ChatToolRegistry.validate(
            callName: "mcp__ghost__run",
            rawArguments: #"{}"#,
            allowed: ["mcp__ghost__run"],
            mcpSpecs: [spec]
        )
        let mcpValidOK: Bool = { if case .valid = validMCP { return true }; return false }()
        let mcpMissingRejected: Bool = { if case .invalid = missingReqMCP { return true }; return false }()
        let mcpUnregRejected: Bool = { if case .invalid = unregMCP { return true }; return false }()
        check("SWIFT-3a. ChatToolRegistry validates registered mcp__* tools and required args", mcpValidOK && mcpMissingRejected && mcpUnregRejected)

        check(
            "SWIFT-3b. ChatToolRegistry rejects absolute sandbox escapes and traversals",
            !ChatToolRegistry.isSafeStudioPath("/etc/passwd")
                && !ChatToolRegistry.isSafeStudioPath("../secrets.txt")
                && !ChatToolRegistry.isSafeStudioPath("~/.ssh/id_rsa")
                && ChatToolRegistry.isSafeStudioPath("outputs/images/test.png")
                && ChatToolRegistry.isSafeStudioPath(NSHomeDirectory() + "/AppData/Ai studio/outputs/a.png")
        )

        // 4. BUG-0006: MCPStdioClient chatty stderr + split stdout chunks + clean stop()
        let mockScript = tmp.appendingPathComponent("mock_chatty_mcp.py")
        let scriptText = """
        import json, sys, time
        sys.stderr.write("chatty-stderr-line\\n" * 400)
        sys.stderr.flush()
        for line in sys.stdin:
            line = line.strip()
            if not line: continue
            req = json.loads(line)
            rid = req.get("id")
            m = req.get("method")
            if m == "initialize":
                resp = json.dumps({"jsonrpc":"2.0","id":rid,"result":{"protocolVersion":"2025-06-18"}})
                sys.stdout.write(resp[:20]); sys.stdout.flush(); time.sleep(0.02)
                sys.stdout.write(resp[20:] + "\\n"); sys.stdout.flush()
            elif m == "tools/list":
                resp = json.dumps({"jsonrpc":"2.0","id":rid,"result":{"tools":[{"name":"ping","description":"Ping","inputSchema":{"type":"object"}}]}})
                sys.stdout.write(resp + "\\n"); sys.stdout.flush()
            elif m == "tools/call":
                resp = json.dumps({"jsonrpc":"2.0","id":rid,"result":{"content":[{"type":"text","text":"pong:" + req["params"]["arguments"].get("x","")}]}})
                sys.stdout.write(resp + "\\n"); sys.stdout.flush()
        """
        do {
            try scriptText.write(to: mockScript, atomically: true, encoding: .utf8)
            let srv = MCPServer(id: "m1", name: "chatty_srv", command: "/usr/bin/python3", args: [mockScript.path], enabled: true, approved: true)
            let client = MCPStdioClient(srv, requestTimeout: 10)
            try client.start()
            let tools = try client.tools()
            let out = try client.call("ping", args: ["x": .string("ok")])
            client.stop()
            check(
                "SWIFT-4. MCPStdioClient survives chatty stderr + split JSON-RPC response + clean stop",
                tools.count == 1 && tools[0].toolName == "ping" && out == "pong:ok" && !client.isRunning()
            )
        } catch {
            check("SWIFT-4. MCPStdioClient chatty/split test", false, error.localizedDescription)
        }

        // 5. BUG-0007: StudioPortConfig defaults + env override + validation
        let defPorts = StudioPortConfig(environment: [:])
        let customPorts = StudioPortConfig(environment: ["AI_STUDIO_PORT": "19001", "AI_STUDIO_GATEWAY_PORT": "99999"])
        check(
            "SWIFT-5. StudioPortConfig matches candidate defaults and honors valid env overrides",
            defPorts.apiPort == 17802
                && defPorts.gatewayPort == 17817
                && defPorts.calcPort == 17809
                && defPorts.computePort == 17810
                && customPorts.apiPort == 19001
                && customPorts.gatewayPort == 17817
                && defPorts.apiBaseURL.absoluteString == "http://127.0.0.1:17802"
        )

        // 6. BUG-0010: RegistryStore.mergeRegistries precedence
        let p1 = RegistryModel(id: "shared-model", source: "primary")
        let l1 = RegistryModel(id: "shared-model", source: "local_override_should_lose")
        let l2 = RegistryModel(id: "local-only-model", source: nil)
        let merged = RegistryStore.mergeRegistries(primary: [p1], localOverlay: [l1, l2])
        check(
            "SWIFT-6. RegistryStore.mergeRegistries gives primary precedence and tags local overlay",
            merged.count == 2
                && merged[0].id == "shared-model"
                && merged[0].source == "primary"
                && merged[1].id == "local-only-model"
                && merged[1].source == "local_overlay"
        )

        // 7. BUG-0013: Dynamic workspace count == 33 (includes Magnitude tab)
        check("SWIFT-7. Workspace.allCases.count matches 33 sidebar destinations", Workspace.allCases.count == 33, "\(Workspace.allCases.count)")

        // 8. Phase 4: MCPRegistry persistence error handling (add, remove, approve/revoke, invalid JSON, write failure, permission failure, reload)
        do {
            let p4Dir = tmp.appendingPathComponent("p4_reg", isDirectory: true)
            let p4File = p4Dir.appendingPathComponent("mcp_servers.json")
            let p4Reg = MCPRegistry(file: p4File)
            let s1 = try p4Reg.add(name: "srv_one", command: "/usr/bin/python3", args: ["-V"])
            let s2 = try p4Reg.add(name: "srv_two", command: "/usr/bin/python3", args: ["-V"])
            try p4Reg.setApproved(s1.id, true)
            try p4Reg.setApproved(s1.id, false)
            try p4Reg.remove(id: s1.id)
            let afterReload = MCPRegistry(file: p4File)
            check(
                "SWIFT-8a. MCPRegistry add/approve/revoke/remove persists across reload",
                afterReload.list().count == 1 && afterReload.list().first?.id == s2.id
            )

            // Simulated write failure on remove(): replace file with non-empty directory so atomic write fails
            let failFile = tmp.appendingPathComponent("p4_fail/mcp_servers.json")
            let failReg = MCPRegistry(file: failFile)
            let keepSrv = try failReg.add(name: "keep_me", command: "/usr/bin/python3", args: [])
            let spec = MCPToolSpec(serverID: keepSrv.id, serverName: keepSrv.name, toolName: "t1", description: "d", inputSchema: [:])
            failReg.cacheTools(keepSrv.id, [spec])
            try FileManager.default.removeItem(at: failFile)
            try FileManager.default.createDirectory(at: failFile.appendingPathComponent("blocker"), withIntermediateDirectories: true)
            var removeThrew = false
            do {
                try failReg.remove(id: keepSrv.id)
            } catch {
                removeThrew = true
            }
            check(
                "SWIFT-8b. MCPRegistry.remove throws and rolls back servers + specs on write failure",
                removeThrew && failReg.list().contains(where: { $0.id == keepSrv.id }) && failReg.lastSaveError != nil
            )

            // Permission failure on setEnabled(): make parent dir read-only (0o500) so atomic temp file creation fails
            let permDir = tmp.appendingPathComponent("p4_perm", isDirectory: true)
            let permFile = permDir.appendingPathComponent("mcp_servers.json")
            let permReg = MCPRegistry(file: permFile)
            let permSrv = try permReg.add(name: "perm_srv", command: "/usr/bin/python3", args: [])
            let origData = try Data(contentsOf: permFile)
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: permDir.path)
            var permThrew = false
            do {
                try permReg.setEnabled(permSrv.id, false)
            } catch {
                permThrew = true
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: permDir.path)
            let afterData = try Data(contentsOf: permFile)
            check(
                "SWIFT-8c. MCPRegistry.setEnabled throws, rolls back, and preserves original file on permission failure",
                permThrew && permReg.list().first(where: { $0.id == permSrv.id })?.enabled == true && origData == afterData
            )

            // Invalid/corrupted JSON on reload()
            let badFile = tmp.appendingPathComponent("p4_bad/mcp_servers.json")
            try FileManager.default.createDirectory(at: badFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "{not valid json".data(using: .utf8)!.write(to: badFile)
            let badReg = MCPRegistry(file: badFile)
            var reloadThrew = false
            do {
                _ = try badReg.reload()
            } catch {
                reloadThrew = true
            }
            check(
                "SWIFT-8d. MCPRegistry.reload surfaces invalid JSON error via lastLoadError",
                reloadThrew && badReg.lastLoadError != nil
            )

            // Credential sanitization in error messages
            let sanitized = MCPRegistry.sanitizeError("write failed Bearer abc123.def token=supersecret sk-1234567890abcdef")
            check(
                "SWIFT-8e. MCPRegistry.sanitizeError redacts bearer/token/sk- credentials",
                !sanitized.contains("abc123") && !sanitized.contains("supersecret") && !sanitized.contains("sk-1234567890")
            )
        } catch {
            check("SWIFT-8. MCPRegistry Phase 4 persistence tests", false, error.localizedDescription)
        }

        // 9. Phase 4: ColabConnectionState semantics
        let sProc: ColabConnectionState = .processStarted
        let sProto: ColabConnectionState = .protocolInitialized
        let sWS: ColabConnectionState = .websocketListenerAvailable(port: 51234)
        let sPaired: ColabConnectionState = .browserPaired
        let sNotebook: ColabConnectionState = .notebookSessionAvailable
        let parsedPort = ColabMCPClient.parseWebSocketPort(from: "Listening on ws://localhost:51234/?token=secret123")
        check(
            "SWIFT-9. ColabConnectionState distinguishes process/protocol/WS from browser pairing & notebook session",
            !sProc.isNotebookVerified && !sProto.isNotebookVerified && !sWS.isNotebookVerified
                && !sPaired.isNotebookVerified && sPaired.isBrowserPairedOrReady
                && sNotebook.isNotebookVerified && parsedPort == 51234
                && sProto.displayLabel.contains("UNPAIRED")
        )

        // 10. Phase A/B/C: SSRF URL Guard, Keychain redaction & cross-plugin isolation, 5-level permissions, Model Compat
        let loopbackURL = "http" + "://127.0.0.1:17802/api/status"
        let localhostURL = "http" + "://localhost:1234/v1/models"
        let metadataURL = "http" + "://169.254.169.254/latest/meta-data/"
        let lanURL = "http" + "://192.168.1.1/"
        let privURL = "http" + "://10.0.0.5/"
        let fileSchemeURL = "file" + ":///tmp/sample.txt"
        check(
            "SWIFT-10a. AgentSecurityGuard blocks SSRF (localhost/RFC1918/metadata/file) and allows public HTTPS",
            AgentSecurityGuard.isAllowedExternalURL("https://modelcontextprotocol.io/specification")
                && !AgentSecurityGuard.isAllowedExternalURL(loopbackURL)
                && !AgentSecurityGuard.isAllowedExternalURL(localhostURL)
                && !AgentSecurityGuard.isAllowedExternalURL(metadataURL)
                && !AgentSecurityGuard.isAllowedExternalURL(lanURL)
                && !AgentSecurityGuard.isAllowedExternalURL(privURL)
                && !AgentSecurityGuard.isAllowedExternalURL(fileSchemeURL)
        )
        let redactedMsg = PluginKeychainStore.redactSecrets("Error Bearer tok_1234567890 sk-abcdefghijklmnop ghp_12345678901234567890")
        check(
            "SWIFT-10b. PluginKeychainStore.redactSecrets scrubs Bearer/sk-/ghp_ credentials",
            !redactedMsg.contains("tok_1234567890")
                && !redactedMsg.contains("sk-abcdefghijklmnop")
                && !redactedMsg.contains("ghp_12345678901234567890")
        )
        let crossPluginDenied = PluginKeychainStore.shared.retrieve(
            requestingPluginID: "other-plugin",
            targetPluginID: "studio-web-search",
            envKey: "BRAVE_API_KEY"
        )
        check(
            "SWIFT-10c. PluginKeychainStore denies cross-plugin secret retrieval",
            crossPluginDenied == nil
        )
        check(
            "SWIFT-10d. AgentSecurityGuard resolves 3-tier model compatibility modes & 5 approval levels",
            AgentSecurityGuard.compatMode(for: "qwen2.5-coder-14b") == .nativeToolCalling
                && AgentSecurityGuard.compatMode(for: "gemma-2-9b") == .jsonCompatAdapter
                && AgentSecurityGuard.compatMode(for: "tinyllama-1.1b") == .safeChatFallback
                && PluginApprovalLevel.allCases.count == 5
        )

        // PD-QA-009 regression: runCLI must drain >64 KB pipe output without
        // deadlocking (previous waitUntilExit-before-read order hung forever
        // on the ~70 KB plugins-summary payload). Launch a child that writes
        // 200 KB and assert the bridge returns all of it, promptly.
        let bigScript = tmp.appendingPathComponent("bigout.py")
        try? "import sys; sys.stdout.write('x' * 200000); sys.stdout.flush()".write(
            to: bigScript, atomically: true, encoding: .utf8)
        let bigProc = Process()
        bigProc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        bigProc.arguments = [bigScript.path]
        let bigPipe = Pipe()
        bigProc.standardOutput = bigPipe
        bigProc.standardError = Pipe()
        var bigOK = false
        do {
            try bigProc.run()
            let drainQueue = DispatchQueue(label: "aistudio.unittest.drain", attributes: .concurrent)
            let drainGroup = DispatchGroup()
            let collectedBox = SyncBox<Data>()
            drainGroup.enter()
            drainQueue.async {
                let d = bigPipe.fileHandleForReading.readDataToEndOfFile()
                collectedBox.set(.success(d))
                drainGroup.leave()
            }
            bigProc.waitUntilExit()
            let drained = drainGroup.wait(timeout: .now() + 10) == .success
            let finalCount = (try? collectedBox.get()?.get().count) ?? 0
            bigOK = drained && finalCount == 200000
        } catch {
            bigOK = false
        }
        check("SWIFT-11. PD-QA-009 pipe drain returns 200 KB child output without deadlock", bigOK)

        // 12. Phase F.2 (QA-F1-001): NextGenSubprocessRunner 18-case hardened regression suite
        func runSync<T: Sendable>(
            timeoutSeconds: TimeInterval = 15,
            _ op: @escaping @Sendable () async throws -> T
        ) -> Result<T, Error> {
            let box = SyncBox<T>()
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                do {
                    let v = try await op()
                    box.set(.success(v))
                } catch {
                    box.set(.failure(error))
                }
                sem.signal()
            }
            if sem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
                return .failure(NextGenClientError.timedOut(command: "test-harness", timeoutSeconds: timeoutSeconds, stderrSnippet: "test watchdog"))
            }
            return box.get() ?? .failure(NextGenClientError.emptyOutput(command: "test-harness", stderrSnippet: ""))
        }

        let pyURL = URL(fileURLWithPath: "/usr/bin/python3")

        // 12a. Small stdout, empty stderr
        let r12a = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import sys; sys.stdout.write('hello')"], commandLabel: "12a", timeout: 5)
        }
        check("SWIFT-12a. Small stdout, empty stderr", (try? r12a.get()).map { $0.exitCode == 0 && String(data: $0.stdout, encoding: .utf8) == "hello" && $0.stderr.isEmpty } ?? false)

        // 12b. Empty stdout, small stderr
        let r12b = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import sys; sys.stderr.write('warn')"], commandLabel: "12b", timeout: 5)
        }
        check("SWIFT-12b. Empty stdout, small stderr", (try? r12b.get()).map { $0.exitCode == 0 && $0.stdout.isEmpty && String(data: $0.stderr, encoding: .utf8) == "warn" } ?? false)

        // 12c. Simultaneous stdout and stderr
        let r12c = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import sys; sys.stdout.write('OUT'); sys.stderr.write('ERR')"], commandLabel: "12c", timeout: 5)
        }
        check("SWIFT-12c. Simultaneous stdout and stderr", (try? r12c.get()).map { String(data: $0.stdout, encoding: .utf8) == "OUT" && String(data: $0.stderr, encoding: .utf8) == "ERR" } ?? false)

        // 12d. Large stdout > 64 KB (200 KB)
        let r12d = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import sys; sys.stdout.write('A'*204800)"], commandLabel: "12d", timeout: 5)
        }
        check("SWIFT-12d. Large stdout (200 KB) drained cleanly", (try? r12d.get()).map { $0.exitCode == 0 && $0.stdout.count == 204800 && !$0.stdoutTruncated } ?? false)

        // 12e. Large stderr > 64 KB (200 KB)
        let r12e = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import sys; sys.stderr.write('E'*204800)"], commandLabel: "12e", timeout: 5)
        }
        check("SWIFT-12e. Large stderr (200 KB) drained cleanly", (try? r12e.get()).map { $0.exitCode == 0 && $0.stderr.count == 204800 && !$0.stderrTruncated } ?? false)

        // 12f. Exact QA-F1-001 reproduction: 128 KB stderr before OK stdout
        let t12f = Date()
        let r12f = runSync {
            try await NextGenSubprocessRunner.run(
                executableURL: pyURL,
                arguments: ["-c", "import sys; sys.stderr.write('E'*131072); sys.stderr.flush(); sys.stdout.write('OK\\n'); sys.stdout.flush()"],
                commandLabel: "12f",
                timeout: 5
            )
        }
        let ms12f = Int(Date().timeIntervalSince(t12f) * 1000)
        check(
            "SWIFT-12f. QA-F1-001 exact repro (128 KB stderr before OK stdout)",
            (try? r12f.get()).map { $0.exitCode == 0 && String(data: $0.stdout, encoding: .utf8) == "OK\n" && $0.stderr.count == 131072 } ?? false,
            "\(ms12f) ms"
        )

        // 12g. Continuous interleaved writes to both stdout and stderr (150 KB each)
        let r12g = runSync {
            try await NextGenSubprocessRunner.run(
                executableURL: pyURL,
                arguments: ["-c", "import sys\nfor _ in range(150):\n sys.stdout.write('O'*1024); sys.stdout.flush()\n sys.stderr.write('E'*1024); sys.stderr.flush()"],
                commandLabel: "12g",
                timeout: 5
            )
        }
        check("SWIFT-12g. Continuous interleaved stdout+stderr (150 KB each)", (try? r12g.get()).map { $0.stdout.count == 153600 && $0.stderr.count == 153600 } ?? false)

        // 12h. Child that never exits -> bounded timeout
        let r12h = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import time; time.sleep(30)"], commandLabel: "12h", timeout: 0.35)
        }
        let ok12h: Bool = { if case .failure(NextGenClientError.timedOut) = r12h { return true }; return false }()
        check("SWIFT-12h. Hung child triggers NextGenClientError.timedOut", ok12h)

        // 12i. Child that holds stdout open (writes partial then sleeps) -> timeout & cleanup
        let r12i = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import sys,time; sys.stdout.write('partial'); sys.stdout.flush(); time.sleep(30)"], commandLabel: "12i", timeout: 0.35)
        }
        let ok12i: Bool = { if case .failure(NextGenClientError.timedOut) = r12i { return true }; return false }()
        check("SWIFT-12i. Child keeping stdout open terminates on timeout", ok12i)

        // 12j. Child that holds stderr open (writes partial then sleeps) -> timeout & cleanup
        let r12j = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import sys,time; sys.stderr.write('partial_err'); sys.stderr.flush(); time.sleep(30)"], commandLabel: "12j", timeout: 0.35)
        }
        let ok12j: Bool = {
            if case .failure(NextGenClientError.timedOut(_, _, let snippet)) = r12j { return snippet.contains("partial_err") }
            return false
        }()
        check("SWIFT-12j. Child keeping stderr open terminates on timeout with snippet", ok12j)

        // 12k. Timeout termination reaps child PID (zero orphan/zombie)
        let pidFile = tmp.appendingPathComponent("hung_pid.txt")
        let r12k = runSync {
            try await NextGenSubprocessRunner.run(
                executableURL: pyURL,
                arguments: ["-c", "import os,time; open('\(pidFile.path)','w').write(str(os.getpid())); time.sleep(30)"],
                commandLabel: "12k",
                timeout: 0.4
            )
        }
        let timedOut12k: Bool = { if case .failure(NextGenClientError.timedOut) = r12k { return true }; return false }()
        let reaped12k: Bool = {
            guard let txt = try? String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
                  let pid = Int32(txt) else { return true }
            return Darwin.kill(pid, 0) != 0
        }()
        check("SWIFT-12k. Timed-out subprocess is terminated and reaped (no orphan)", timedOut12k && reaped12k)

        // 12l. Swift Task cancellation terminates child and throws cancelled
        let r12l: Result<Bool, Error> = runSync {
            let task = Task {
                try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: ["-c", "import time; time.sleep(30)"], commandLabel: "12l", timeout: 10)
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
            task.cancel()
            do {
                _ = try await task.value
                return false
            } catch NextGenClientError.cancelled {
                return true
            } catch {
                return false
            }
        }
        check("SWIFT-12l. Swift Task cancellation terminates child and throws .cancelled", (try? r12l.get()) == true)

        // 12m. Non-zero exit + secret redaction in stderr snippet
        let r12m = runSync {
            try await NextGenSubprocessRunner.run(
                executableURL: pyURL,
                arguments: ["-c", "import sys; sys.stderr.write('Auth failed Bearer tok_secret123456 sk-abcdefghijklmnop'); sys.exit(7)"],
                commandLabel: "12m",
                timeout: 5
            )
        }
        let ok12m: Bool = {
            guard let res = try? r12m.get() else { return false }
            let clean = NextGenSubprocessRunner.sanitizeStderr(res.stderr)
            return res.exitCode == 7 && !clean.contains("tok_secret123456") && !clean.contains("sk-abcdefghijklmnop")
        }()
        check("SWIFT-12m. Non-zero exit preserved and secrets redacted from stderr", ok12m)

        // 12n. Failed process launch
        let r12n = runSync {
            try await NextGenSubprocessRunner.run(executableURL: URL(fileURLWithPath: "/nonexistent/binary/path"), arguments: [], commandLabel: "12n", timeout: 5)
        }
        let ok12n: Bool = { if case .failure(NextGenClientError.launchFailed) = r12n { return true }; return false }()
        check("SWIFT-12n. Missing executable throws NextGenClientError.launchFailed", ok12n)

        // 12o. Paths containing spaces (no shell interpolation)
        let spacedDir = tmp.appendingPathComponent("dir with spaces", isDirectory: true)
        try? FileManager.default.createDirectory(at: spacedDir, withIntermediateDirectories: true)
        let spacedScript = spacedDir.appendingPathComponent("hello world.py")
        try? "import sys; print('spaced_ok:' + sys.argv[1])".write(to: spacedScript, atomically: true, encoding: .utf8)
        let r12o = runSync {
            try await NextGenSubprocessRunner.run(executableURL: pyURL, arguments: [spacedScript.path, "arg with spaces"], commandLabel: "12o", timeout: 5)
        }
        check("SWIFT-12o. Paths & args containing spaces execute safely without shell", (try? r12o.get()).map { String(data: $0.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) == "spaced_ok:arg with spaces" } ?? false)

        // 12p. Valid JSON, malformed JSON, and explicit output cap truncation flag
        let r12pCap = runSync {
            try await NextGenSubprocessRunner.run(
                executableURL: pyURL,
                arguments: ["-c", "import sys; sys.stdout.write('X'*4096)"],
                commandLabel: "12p-cap",
                timeout: 5,
                maxStdoutBytes: 1024
            )
        }
        let validJSON = (try? JSONSerialization.jsonObject(with: Data(#"{"ok":true}"#.utf8))) != nil
        let badJSONRejected = (try? JSONSerialization.jsonObject(with: Data("{bad".utf8))) == nil
        check(
            "SWIFT-12p. Explicit output cap truncates without deadlock + JSON validation",
            validJSON && badJSONRejected && ((try? r12pCap.get()).map { $0.stdout.count == 1024 && $0.stdoutTruncated } ?? false)
        )

        // 12q. Explicit timeout policy covers fast/medium/long/default command classes
        check(
            "SWIFT-12q. NextGenTimeoutPolicy assigns fast(30s)/medium(120s)/long(600s)/default(60s)",
            NextGenTimeoutPolicy.timeout(for: "eval-summary") == 30
                && NextGenTimeoutPolicy.timeout(for: "dataset-inspect-hf") == 120
                && NextGenTimeoutPolicy.timeout(for: "kaggle-submit") == 600
                && NextGenTimeoutPolicy.timeout(for: "eval-run") == 600
                && NextGenTimeoutPolicy.timeout(for: "unknown-cmd") == 60
        )

        // 12r. Repeated execution (15 iterations) verifies zero intermittent hangs/races
        var repeatOK = true
        for i in 0..<15 {
            let rr = runSync {
                try await NextGenSubprocessRunner.run(
                    executableURL: pyURL,
                    arguments: ["-c", "import sys; sys.stderr.write('W'*70000); sys.stdout.write('iter:\(i)')"],
                    commandLabel: "12r-\(i)",
                    timeout: 5
                )
            }
            guard let res = try? rr.get(), res.exitCode == 0,
                  String(data: res.stdout, encoding: .utf8) == "iter:\(i)",
                  res.stderr.count == 70000 else {
                repeatOK = false
                break
            }
        }
        check("SWIFT-12r. 15x repeated 70 KB stderr + stdout runs complete without race/hang", repeatOK)

        // 13. Phase L (PK-SEC-001): MCPToolBridge routes exclusively through Python ToolGateway & fails closed
        let bridgeForTest = MCPToolBridge()
        let capturedTool = SyncBox<String>()
        let r13a: Result<String, Error> = runSync {
            await bridgeForTest.setGatewayExecutorForTesting { toolName, _, convID, _, _, _ in
                capturedTool.set(.success("\(toolName)|\(convID)"))
                return APIClient.ToolGatewayExecuteResponse(
                    httpStatus: 200, ok: true, code: nil, status: "ok", error: nil,
                    approvalID: nil, approvalToken: nil, requestID: "req-13a",
                    activityID: "act-13a", resultText: "gateway-ok"
                )
            }
            return try await bridgeForTest.call(
                "mcp__local-ai-studio__list_capabilities",
                args: [:],
                conversationID: "conv-13a"
            )
        }
        check(
            "SWIFT-13a. MCPToolBridge.call routes exclusively through ToolGateway seam",
            (try? r13a.get()) == "gateway-ok"
                && (try? capturedTool.get()?.get()) == "mcp__local-ai-studio__list_capabilities|conv-13a"
        )

        let r13b: Result<String, Error> = runSync {
            await bridgeForTest.setGatewayExecutorForTesting { _, _, _, _, _, _ in
                return APIClient.ToolGatewayExecuteResponse(
                    httpStatus: 202, ok: false, code: "APPROVAL_REQUIRED", status: "pending_approval",
                    error: "Explicit approval required", approvalID: "app-123", approvalToken: "tok-xyz",
                    requestID: "req-13b", activityID: "act-13b", resultText: nil
                )
            }
            return try await bridgeForTest.call("mcp__local-ai-studio__calculate", args: ["op": .string("eval")])
        }
        let ok13b: Bool = {
            if case .failure(MCPBridgeError.approvalRequired(let id, _)) = r13b { return id == "app-123" }
            return false
        }()
        check("SWIFT-13b. MCPToolBridge.call fails closed on 202 APPROVAL_REQUIRED", ok13b)

        let r13c: Result<String, Error> = runSync {
            await bridgeForTest.setGatewayExecutorForTesting { _, _, _, _, _, _ in
                return APIClient.ToolGatewayExecuteResponse(
                    httpStatus: 429, ok: false, code: "RATE_LIMIT_EXCEEDED", status: "rate_limited",
                    error: "Rate limit exceeded", approvalID: nil, approvalToken: nil,
                    requestID: "req-13c", activityID: "act-13c", resultText: nil
                )
            }
            return try await bridgeForTest.call("mcp__local-ai-studio__calculate", args: ["op": .string("eval")])
        }
        let ok13c: Bool = {
            if case .failure(MCPBridgeError.rateLimited) = r13c { return true }
            return false
        }()
        check("SWIFT-13c. MCPToolBridge.call fails closed on 429 RATE_LIMIT_EXCEEDED", ok13c)

        let r13d: Result<String, Error> = runSync {
            await bridgeForTest.setGatewayExecutorForTesting { _, _, _, _, _, _ in
                throw APIError.backendUnavailable
            }
            return try await bridgeForTest.call("mcp__local-ai-studio__calculate", args: ["op": .string("eval")])
        }
        let ok13d: Bool = {
            if case .failure(MCPBridgeError.gatewayUnavailable) = r13d { return true }
            return false
        }()
        check("SWIFT-13d. MCPToolBridge.call fails closed on unreachable Studio API (no local fallback)", ok13d)

        // 14. Model Optimization integration: port config, env override, loopback URLs, and sidebar workspace registration
        let magDefault = StudioPortConfig(environment: [:])
        let magCustom = StudioPortConfig(environment: ["AI_STUDIO_MAGNITUDE_PORT": "10150"])
        check(
            "SWIFT-14. Model Optimization port config, loopback URLs, and Workspace.magnitude registration",
            magDefault.magnitudePort == 10100
                && magCustom.magnitudePort == 10150
                && magDefault.magnitudeBaseURL.absoluteString == "http://127.0.0.1:10100"
                && magDefault.magnitudeOpenAIURL.absoluteString == "http://127.0.0.1:10100/inference/v1"
                && magDefault.magnitudeAnthropicURL.absoluteString == "http://127.0.0.1:10100/inference/anthropic"
                && Workspace.allCases.contains(.magnitude)
                && Workspace.magnitude.title == "Model Optimization"
        )

        // 15. Optimized model ID fuzzy matching (exact, case-insensitive, publisher/quant/local: stripped, optional nil vs fallback)
        let pool = ["Qwen/Qwen3-30B-A3B:Q4_K_M", "mlx-community/qwen3.8_9b_distill@4bit", "local:lfm3-1.7b-q4_k_m:e75705dc4878"]
        check(
            "SWIFT-15. ServiceManager.matchedOptimizedModelID & matchOptimizedModelID resolve publisher/quant/local: variants cleanly",
            ServiceManager.matchedOptimizedModelID("Qwen/Qwen3-30B-A3B:Q4_K_M", available: pool) == "Qwen/Qwen3-30B-A3B:Q4_K_M"
                && ServiceManager.matchedOptimizedModelID("qwen3-30b-a3b", available: pool) == "Qwen/Qwen3-30B-A3B:Q4_K_M"
                && ServiceManager.matchedOptimizedModelID("qwen3.8-9b-distill", available: pool) == "mlx-community/qwen3.8_9b_distill@4bit"
                && ServiceManager.matchedOptimizedModelID("lfm3-1.7b", available: pool) == "local:lfm3-1.7b-q4_k_m:e75705dc4878"
                && ServiceManager.matchedOptimizedModelID("unlisted-model", available: pool) == nil
                && ServiceManager.matchOptimizedModelID("unlisted-model", available: pool) == "unlisted-model"
        )

        // 16. CLI model list parser extracts local/discovered models while filtering table headers & duplicates
        let sampleCLI = """
        MODEL                                SIZE    SOURCE
        ------------------------------------ ------- ---------
        Qwen/Qwen3-30B-A3B:Q4_K_M            18.4GB  lm-studio
        * mlx-community/gemma-4-12b-it       7.2GB   huggingface-cache
        Qwen/Qwen3-30B-A3B:Q4_K_M            18.4GB  lm-studio
        """
        let parsedCLI = ServiceManager.parseCLIModelList(sampleCLI)
        check(
            "SWIFT-16. ServiceManager.parseCLIModelList extracts deduplicated model IDs from CLI output",
            parsedCLI == ["Qwen/Qwen3-30B-A3B:Q4_K_M", "mlx-community/gemma-4-12b-it"]
                && ServiceManager.matchedOptimizedModelID("gemma-4-12b-it", available: parsedCLI) == "mlx-community/gemma-4-12b-it"
        )

        // 17. Model Optimization sidebar placement directly below Live Models + 8 agent harnesses + strict model ID validation
        let controlIdxLive = Workspace.controlSection.firstIndex(of: .liveModels)
        let controlIdxMag = Workspace.controlSection.firstIndex(of: .magnitude)
        check(
            "SWIFT-17. Model Optimization sits directly below Live Models, lists 8 harnesses, and validates IDs",
            controlIdxLive != nil
                && controlIdxMag == controlIdxLive.map { $0 + 1 }
                && !Workspace.workspaceSection.contains(.magnitude)
                && ServiceManager.supportedAgentHarnesses.count == 8
                && ServiceManager.isValidOptimizedModelID("Qwen/Qwen3-30B-A3B:Q4_K_M")
                && !ServiceManager.isValidOptimizedModelID("--flag")
                && !ServiceManager.isValidOptimizedModelID("")
        )

        // 18. Regression: /inference/v1/models lists ALL available on-disk models (e.g. 7); never report them as loaded
        let plainCatalogJSON = Data(#"{"object":"list","data":[{"id":"m1"},{"id":"m2"},{"id":"m3"},{"id":"m4"},{"id":"m5"},{"id":"m6"},{"id":"m7"}]}"#.utf8)
        let idleStatusJSON = Data(#"{"running":true,"activeModel":null,"models":[{"id":"m1","status":"downloaded"},{"id":"m2","status":"available"}]}"#.utf8)
        let oneLoadedJSON = Data(#"{"running":true,"activeModel":"Qwen/Qwen3-30B-A3B:Q4_K_M","models":[{"id":"Qwen/Qwen3-30B-A3B:Q4_K_M","status":"loaded"},{"id":"m2","status":"downloaded"}]}"#.utf8)
        check(
            "SWIFT-18. parseLoadedModels distinguishes loaded-in-RAM from on-disk available catalog",
            ServiceManager.parseLoadedModelsFromJSON(plainCatalogJSON) == nil
                && ServiceManager.parseLoadedModelsFromJSON(idleStatusJSON) == []
                && ServiceManager.parseLoadedModelsFromJSON(oneLoadedJSON) == ["Qwen/Qwen3-30B-A3B:Q4_K_M"]
                && ServiceManager.parseLoadedModelsFromStatusText("Service: Ready on 127.0.0.1:10100\nNo active model") == []
                && ServiceManager.parseLoadedModelsFromStatusText("Active model: Qwen/Qwen3-30B-A3B:Q4_K_M (Loaded)") == ["Qwen/Qwen3-30B-A3B:Q4_K_M"]
                && ServiceManager.parseLoadedModelsFromListText("qwen3-30b:q4  18GB  downloaded\nqwen3-8b:q4  8GB  active\ngemma-4-12b  4GB  not loaded") == ["qwen3-8b:q4"]
        )

        let liveStatusLoaded = "MacBook Pro · Apple M5 Pro\nMemory\n  Weights    1 GB\nCurrent model\n  LFM3 1.7B (Q4_K_M) — Ready\n"
        let liveStatusANSI = "\u{001B}[1mCurrent model\u{001B}[0m\n  \u{001B}[32mLFM3 1.7B (Q4_K_M)\u{001B}[0m — Ready\n"
        let liveStatusNone = "MacBook Pro · Apple M5 Pro\nCurrent model\n  None\n"
        let liveAvail = ["local:inkling-2-mini-iq3_s:012effe4f4b3", "local:lfm3-1.7b-q4_k_m:e75705dc4878"]
        check(
            "SWIFT-19. parseLoadedModelsFromStatusText resolves two-line and ANSI Magnitude display names",
            ServiceManager.parseLoadedModelsFromStatusText(liveStatusLoaded, available: liveAvail) == ["local:lfm3-1.7b-q4_k_m:e75705dc4878"]
                && ServiceManager.parseLoadedModelsFromStatusText(liveStatusANSI, available: liveAvail) == ["local:lfm3-1.7b-q4_k_m:e75705dc4878"]
                && ServiceManager.parseLoadedModelsFromStatusText(liveStatusNone, available: liveAvail) == []
        )

        // 20. BUG-012 regression: MCP 2026-07-28 _meta envelope carries BOTH protocolVersion AND clientCapabilities on discover + tools/list
        let mock2026Script = """
import json, sys
for line in sys.stdin:
    line = line.strip()
    if not line: continue
    req = json.loads(line)
    rid = req.get("id")
    method = req.get("method")
    meta = (req.get("params") or {}).get("_meta") or {}
    if meta.get("io.modelcontextprotocol/protocolVersion") != "2026-07-28" or not isinstance(meta.get("io.modelcontextprotocol/clientCapabilities"), dict):
        resp = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32602, "message": "params._meta missing required 2026-07-28 envelope keys"}}
    elif method == "server/discover":
        resp = {"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2026-07-28", "serverInfo": {"name": "mock2026", "version": "1.0"}}}
    elif method == "tools/list":
        resp = {"jsonrpc": "2.0", "id": rid, "result": {"tools": [{"name": "ddg_search", "description": "Search", "inputSchema": {"type": "object"}}]}}
    else:
        resp = {"jsonrpc": "2.0", "id": rid, "result": {}}
    sys.stdout.write(json.dumps(resp) + "\\n")
    sys.stdout.flush()
"""
        let mock2026Srv = MCPServer(id: "mock2026", name: "mock2026", command: "/usr/bin/python3", args: ["-u", "-c", mock2026Script], enabled: true, approved: true)
        let client2026 = MCPStdioClient(mock2026Srv, requestTimeout: 10)
        var mcp2026OK = false
        do {
            try client2026.start()
            let discovered = try client2026.tools()
            mcp2026OK = client2026.protocolVersion() == "2026-07-28"
                && discovered.count == 1
                && discovered[0].toolName == "ddg_search"
        } catch {
            mcp2026OK = false
        }
        client2026.stop()
        check("SWIFT-20. BUG-012 MCP 2026-07-28 _meta carries protocolVersion + clientCapabilities on discover & tools/list", mcp2026OK)

        // 21. Part 5: DiagnosticsEnvelope & RouteDecision explainability decoding
        let diagSample = Data(#"""
        {
          "ok": true,
          "exported_path": "/tmp/diag_test.json",
          "diagnostics": {
            "schema_version": "1.0",
            "generated_at": "2026-12-15T17:00:00Z",
            "privacy_redacted": true,
            "health_status": "healthy",
            "hardware": {"machine": "Mac17,9", "chip": "Apple M5 Pro", "cores": 18, "ram_gb": 24.0, "os": "macOS 26.3", "disk_free_gb": 1380.5, "disk_total_gb": 1995.2},
            "database": {"exists": true, "size_mb": 5.75, "integrity": "ok", "journal_mode": "wal", "active_leases": 0, "mcp_governance": {"total": 12, "approved": 12, "unapproved": 0}},
            "recommendations": ["All checked subsystems are healthy."]
          }
        }
        """#.utf8)
        let routeSample = Data(#"""
        {
          "ok": true,
          "decision": {
            "model": "qwen2.5-coder-7b",
            "reason": "resident_reuse",
            "explanation": "Reusing resident model qwen2.5-coder-7b in balanced mode to avoid cold-load latency.",
            "privacy_boundary": "local_only",
            "resident_hit": true,
            "est_mb": 5200,
            "admission_mb": 14000,
            "fallback": false,
            "context": 8192
          }
        }
        """#.utf8)
        let decodedDiag = try? JSONDecoder().decode(DiagnosticsEnvelope.self, from: diagSample)
        let decodedRoute = try? JSONDecoder().decode(RouteEnvelope.self, from: routeSample)
        check(
            "SWIFT-21. Part 5 DiagnosticsEnvelope & RouteDecision explainability decode cleanly",
            decodedDiag?.ok == true
                && decodedDiag?.diagnostics?.privacyRedacted == true
                && decodedDiag?.diagnostics?.healthStatus == "healthy"
                && decodedDiag?.diagnostics?.database?.mcpGovernance?.approved == 12
                && decodedDiag?.exportedPath == "/tmp/diag_test.json"
                && decodedRoute?.decision?.residentHit == true
                && decodedRoute?.decision?.privacyBoundary == "local_only"
                && (decodedRoute?.decision?.explanation?.contains("cold-load") == true)
        )

        // 22. Kaggle 4-mode model selection: Heretic 9B preset, Custom HF entry, persistence, no fallback, invalid repo, feasibility gating
        let testSuiteName = "aistudio.unittest.kaggle.\(UUID().uuidString.prefix(8))"
        let testDefaults = UserDefaults(suiteName: testSuiteName)!
        defer { testDefaults.removePersistentDomain(forName: testSuiteName) }

        // 22a. Local GGUF Heretic path maps to exact upstream Safetensors (never unsloth/Qwen3-8B or Qwen/Qwen3.5-9B)
        let mappedState = KaggleModelSelectionState.load(
            from: testDefaults,
            keyPrefix: "k.",
            initialBaseModel: "/Users/abhijeetmiskin/.lmstudio/models/mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF"
        )
        check(
            "SWIFT-22a. Local Heretic GGUF maps to exact upstream Safetensors without Qwen3-8B fallback",
            mappedState.mode == .localMapping
                && mappedState.activeHFModelID == KaggleModelSelectionState.heretic9BRepo
                && mappedState.activeHFModelID != "unsloth/Qwen3-8B-unsloth-bnb-4bit"
                && mappedState.activeHFModelID != "Qwen/Qwen3.5-9B"
                && mappedState.validationError == nil
        )

        // 22b. Recommended Heretic 9B preset displays exact repo, architecture, precision & lineage
        var hereticState = mappedState
        hereticState.selectHereticCheckpoint()
        let hereticMeta = hereticState.resolvedCheckpoint
        check(
            "SWIFT-22b. Recommended Heretic 9B preset exposes exact repo, qwen35 arch, FP16 cast, lineage & requires probe",
            hereticState.mode == .recommendedHeretic
                && hereticState.activeHFModelID == "nurdich/Qwen3.8-9B-Distill-uncensored-heretic"
                && hereticMeta.repo == "nurdich/Qwen3.8-9B-Distill-uncensored-heretic"
                && hereticMeta.architecture.contains("qwen35")
                && hereticMeta.precision.contains("FP16")
                && hereticMeta.lineage.contains("Qwen/Qwen3.5-9B")
                && hereticMeta.requiresFeasibilityProbe == true
        )

        // 22c. Custom HF model entry persists across reload and is never overwritten by Unsloth preset changes
        var customState = hereticState
        customState.setCustomHFModelID("my-lab/custom-heretic-9b-sft")
        customState.selectedUnslothPreset = "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit"
        customState.save(to: testDefaults, keyPrefix: "k.")
        let reloadedCustom = KaggleModelSelectionState.load(
            from: testDefaults,
            keyPrefix: "k.",
            initialBaseModel: "/Users/abhijeetmiskin/.lmstudio/models/mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF"
        )
        check(
            "SWIFT-22c. Custom HF model ID persists across reload and stays separate from Unsloth preset",
            reloadedCustom.mode == .customHF
                && reloadedCustom.activeHFModelID == "my-lab/custom-heretic-9b-sft"
                && reloadedCustom.selectedUnslothPreset == "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit"
        )

        // 22d. Invalid / GGUF-only / unmapped local model shows exact error with zero silent fallback
        let unmappedDefaults = UserDefaults(suiteName: testSuiteName + ".unmapped")!
        defer { unmappedDefaults.removePersistentDomain(forName: testSuiteName + ".unmapped") }
        let unmappedLocal = KaggleModelSelectionState.load(
            from: unmappedDefaults,
            keyPrefix: "u.",
            initialBaseModel: "/Users/abhijeetmiskin/models/unknown-local-model.gguf"
        )
        var badGGUFState = customState
        badGGUFState.setCustomHFModelID("mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF")
        var badFmtState = customState
        badFmtState.setCustomHFModelID("invalid repo without slash")
        check(
            "SWIFT-22d. Invalid, GGUF-only, and unmapped local repos fail validation without silent fallback",
            unmappedLocal.mode == .localMapping
                && unmappedLocal.activeHFModelID.isEmpty
                && unmappedLocal.validationError != nil
                && badGGUFState.validationError != nil
                && badFmtState.validationError != nil
        )

        // 22e. GPU feasibility gating blocks full training until exact checkpoint passes probe
        check(
            "SWIFT-22e. GPU feasibility gating blocks Heretic 9B until exact checkpoint passes probe",
            hereticState.canStartFullTraining(passedFeasibilityRepos: []) == false
                && hereticState.canStartFullTraining(passedFeasibilityRepos: ["Qwen/Qwen3.5-9B"]) == false
                && hereticState.canStartFullTraining(passedFeasibilityRepos: ["nurdich/Qwen3.8-9B-Distill-uncensored-heretic"]) == true
        )

        // 23. Privacy gate & 8-dimension verified status panel (never hardcoded green)
        let defaultPriv = KagglePrivacyAuditState.unverified
        let exposedPayload: [String: Any] = [
            "gate_passed": true,
            "audited_at": "2026-12-17T18:50:00Z",
            "blockers": [],
            "checks": [
                "notebook_visibility": ["status": "public_exposed", "detail": "Public"],
                "dataset_visibility": ["status": "private_verified", "detail": "Private"],
                "training_output_visibility": ["status": "private_verified", "detail": "Private"],
                "checkpoint_visibility": ["status": "private_verified", "detail": "Private"],
                "adapter_visibility": ["status": "private_verified", "detail": "Private"],
                "exported_model_visibility": ["status": "private_verified", "detail": "Private"],
                "credential_scan_status": ["status": "private_verified", "detail": "Clean"],
                "external_upload_status": ["status": "private_verified", "detail": "Disabled"],
            ],
        ]
        let parsedExposed = KagglePrivacyAuditState.parse(from: exposedPayload)
        let allPrivatePayload: [String: Any] = [
            "gate_passed": true,
            "audited_at": "2026-12-17T18:50:00Z",
            "blockers": [],
            "checks": [
                "notebook_visibility": ["status": "private_verified", "detail": "Private"],
                "dataset_visibility": ["status": "private_verified", "detail": "Private"],
                "training_output_visibility": ["status": "private_verified", "detail": "Private"],
                "checkpoint_visibility": ["status": "private_verified", "detail": "Private"],
                "adapter_visibility": ["status": "private_verified", "detail": "Private"],
                "exported_model_visibility": ["status": "private_verified", "detail": "Private"],
                "credential_scan_status": ["status": "private_verified", "detail": "Clean"],
                "external_upload_status": ["status": "private_verified", "detail": "Disabled"],
            ],
        ]
        let parsedPass = KagglePrivacyAuditState.parse(from: allPrivatePayload)
        check(
            "SWIFT-23. Privacy gate defaults to blocked, rejects any public_exposed check, and passes only when all 8 checks are private_verified",
            defaultPriv.gatePassed == false
                && defaultPriv.checks.count == 8
                && parsedExposed.gatePassed == false
                && parsedPass.gatePassed == true
                && parsedPass.checks.allSatisfy(\.isVerifiedPrivate)
        )

        // 24. Hugging Face Keychain redaction & Heretic 9B Mac MLX mapping
        let hfRedacted = PluginKeychainStore.redactSecrets("Auth failed for hf_AbCdEfGhIjKlMnOpQrStUvWxYz1234")
        check(
            "SWIFT-24. HuggingFaceAuthStore maps Heretic 9B GGUF/repo for Mac Metal MLX & Keychain redacts hf_ tokens",
            HuggingFaceAuthStore.isMappableHeretic9B("/Users/abhijeetmiskin/.lmstudio/models/mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF")
                && HuggingFaceAuthStore.isMappableHeretic9B("nurdich/Qwen3.8-9B-Distill-uncensored-heretic")
                && !HuggingFaceAuthStore.isMappableHeretic9B("/tmp/random-other.gguf")
                && !hfRedacted.contains("hf_AbCdEfGhIjKlMnOpQrStUvWxYz1234")
                && hfRedacted.contains("[REDACTED]")
        )

        // 25. Deep research tool selection + sidebar keeps creative/training studios while excluding bloat
        let deepResearchSel = ChatToolRegistry.select(for: "Do deep research on M5 Pro unified memory bandwidth with sources")
        check(
            "SWIFT-25. Deep research selects web_search + fetch_url (maxRounds=6) and sidebar includes training/datasets/video/library without workflows/observability",
            ChatToolRegistry.maxRounds == 6
                && deepResearchSel.names.contains("web_search")
                && deepResearchSel.names.contains("fetch_url")
                && Workspace.controlSection.contains(.training)
                && Workspace.controlSection.contains(.datasets)
                && Workspace.workspaceSection.contains(.video)
                && Workspace.workspaceSection.contains(.library)
                && !Workspace.controlSection.contains(.workflows)
                && !Workspace.controlSection.contains(.observability)
        )

        print("\nNATIVE SWIFT UNIT TESTS: \(passed)/\(passed + failed) passed")
        exit(failed == 0 ? 0 : 1)
    }
}
