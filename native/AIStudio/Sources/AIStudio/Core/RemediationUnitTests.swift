import Foundation

/// Native Swift unit test runner (`AIStudio --unit-tests`) covering all Swift-side
/// post-QA remediation fixes in an isolated temporary directory without touching
/// canonical state or requiring Xcode/XCTest.
@MainActor
enum RemediationUnitTests {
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

        // 7. BUG-0013: Dynamic workspace count == 32
        check("SWIFT-7. Workspace.allCases.count matches 32 sidebar destinations", Workspace.allCases.count == 32, "\(Workspace.allCases.count)")

        print("\nNATIVE SWIFT UNIT TESTS: \(passed)/\(passed + failed) passed")
        exit(failed == 0 ? 0 : 1)
    }
}
