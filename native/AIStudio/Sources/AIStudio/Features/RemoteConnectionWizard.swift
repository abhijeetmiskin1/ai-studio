import AppKit
import SwiftUI

/// Two-step remote connection flow for notebook providers. It generates one
/// setup cell, imports the resulting registration JSON, and generates typed
/// job cells. Manual registration is labelled owner-imported, never live.
struct RemoteConnectionWizard: View {
    @Environment(\.dismiss) private var dismiss
    @State private var resource = "modelscope-cpu"
    @State private var registrationText = ""
    @State private var jobText = "AI Studio remote CPU test"
    @State private var operation = "wordcount"
    @State private var jobCapability = "dataset"
    @State private var copied: String?
    @State private var error: String?
    @State private var registered: ComputeNode?
    @State private var busy = false

    private let resources = [
        ("modelscope-cpu", "ModelScope CPU", "modelscope-cpu-notebook", "modelscope-cpu-placeholder"),
        ("modelscope-gpu", "ModelScope GPU", "modelscope-gpu-notebook", "modelscope-gpu-placeholder"),
        ("generic-notebook", "Generic notebook", "generic-ssh", "generic-ssh-node"),
    ]

    private var selected: (String, String, String, String) {
        resources.first { $0.0 == resource } ?? resources[0]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Connect Remote Resource").font(.system(size: 18, weight: .semibold))
                        Text("Start the notebook, paste one setup cell, then import the result.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button("Close") { dismiss() }.buttonStyle(QuietButtonStyle())
                }
                if let error { ErrorBanner(message: error) }
                if let registered {
                    HStack(spacing: 8) {
                        StatusPill(text: "Owner-imported", color: Theme.vizBlue, symbol: "link")
                        Text("\(registered.displayName) · \(registered.cpuCount ?? 0) CPU · \(registered.systemRamMb ?? 0) MB")
                            .font(.system(size: 11))
                    }
                }
                SectionCard(title: "1. Select resource", subtitle: "Only supported actions are shown") {
                    Picker("Resource", selection: $resource) {
                        ForEach(resources, id: \.0) { item in Text(item.1).tag(item.0) }
                    }
                    HStack(spacing: 8) {
                        Button("Open Notebook") {
                            NSWorkspace.shared.open(URL(string: "https://modelscope.ai/my/mynotebook")!)
                        }.buttonStyle(QuietButtonStyle())
                        Button("Copy Setup Cell") { copy(setupCell, label: "setup cell") }
                            .buttonStyle(QuietButtonStyle())
                    }
                }
                SectionCard(title: "2. Run the setup cell", subtitle: "Paste into the notebook and run once; it prints registration JSON") {
                    Text(setupCell)
                        .font(.system(size: 9.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                }
                SectionCard(title: "3. Import registration", subtitle: "Paste the JSON printed by the setup cell") {
                    TextEditor(text: $registrationText)
                        .font(.system(size: 10, design: .monospaced))
                        .frame(height: 130)
                    HStack(spacing: 8) {
                        Button(busy ? "Registering…" : "Register Resource") { Task { await register() } }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(busy || registrationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let copied { Text(copied).font(.system(size: 10)).foregroundStyle(Theme.textSecondary) }
                    }
                }
                SectionCard(title: "Typed job cell", subtitle: "Generate a workload cell for this resource without writing JSON") {
                    TextField("Input text", text: $jobText)
                    Picker("Capability", selection: $jobCapability) {
                        Text("dataset").tag("dataset")
                        Text("evaluation").tag("evaluation")
                        Text("resource discovery").tag("resource_discovery")
                        Text("GPU smoke").tag("gpu_smoke")
                    }
                    Picker("Operation", selection: $operation) {
                        Text("wordcount").tag("wordcount")
                        Text("upper").tag("upper")
                        Text("reverse").tag("reverse")
                    }
                    Button("Copy Job Cell") { copy(jobCell, label: "job cell") }
                        .buttonStyle(QuietButtonStyle())
                }
            }
            .padding(20)
        }
        .frame(minWidth: 720, minHeight: 640)
        .background(Theme.background)
    }

    private var workerBase64: String {
        let path = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/remote/notebook/worker.py")
        guard let data = try? Data(contentsOf: path) else { return "" }
        return data.base64EncodedString()
    }

    private var setupCell: String {
        let provider = selected.2
        let node = selected.3
        let display = selected.1
        return """
        import base64, hashlib, json, os, platform, sys, time
        root = "/mnt/workspace/ai-studio" if os.path.isdir("/mnt/workspace") else os.path.join(os.getcwd(), "ai-studio")
        path = os.path.join(root, "notebook", "worker.py")
        expected = "1.3.0"
        current = ""
        if os.path.isfile(path):
            current = open(path, encoding="utf-8", errors="ignore").read(4096)
        if ('WORKER_VERSION = "%s"' % expected) not in current:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            open(path, "wb").write(base64.b64decode("\(workerBase64)"))
            print("worker updated to", expected)
        else:
            print("worker already current:", expected)
        machine_id = ""
        try:
            machine_id = open("/etc/machine-id", encoding="utf-8").read().strip()
        except Exception:
            pass
        identity = hashlib.sha256((machine_id or platform.node()).encode()).hexdigest()[:16]
        info = {
          "schema_version": "ai-studio.remote-registration/1",
          "provider_id": "\(provider)",
          "node_id": "\(node)",
          "display_name": "\(display) (imported)",
          "instance_id": identity,
          "worker_version": expected,
          "protocol_version": "ai-studio.remote/1",
          "os": platform.system(),
          "cpu_arch": platform.machine(),
          "cpu_count": os.cpu_count(),
          "system_ram_mb": round(os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") / (1024*1024)),
          "persistent_storage": root,
          "allowed_capabilities": ["dataset", "evaluation", "analysis"] if not os.path.exists("/usr/local/cuda") else ["dataset", "evaluation", "analysis", "gpu_smoke"],
          "measured_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
          "verification": "owner_imported"
        }
        print(json.dumps(info, indent=2))
        """
    }

    private var jobCell: String {
        let payload: String
        switch jobCapability {
        case "dataset":
            payload = "{\"capability\":\"dataset\",\"payload\":{\"text\":\(jsonString(jobText)),\"operation\":\"\(operation)\"}}"
        case "evaluation":
            payload = "{\"capability\":\"evaluation\",\"payload\":{\"expected\":\(jsonString(jobText)),\"actual\":\(jsonString(jobText))}}"
        case "gpu_smoke":
            payload = "{\"capability\":\"gpu_smoke\",\"payload\":{}}"
        default:
            payload = "{\"capability\":\"resource_discovery\",\"payload\":{}}"
        }
        return """
        import base64, json, os, subprocess, sys
        root = "/mnt/workspace/ai-studio" if os.path.isdir("/mnt/workspace") else os.path.join(os.getcwd(), "ai-studio")
        worker = os.path.join(root, "notebook", "worker.py")
        job = \(payload)
        proc = subprocess.run([sys.executable, worker], input=json.dumps(job), text=True, capture_output=True, timeout=120)
        print(proc.stdout or proc.stderr)
        """
    }

    private func jsonString(_ value: String) -> String {
        let data = try? JSONEncoder().encode(value)
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    private func copy(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = "\(label) copied"
    }

    @MainActor private func register() async {
        busy = true
        defer { busy = false }
        error = nil
        do {
            guard let data = registrationText.data(using: .utf8),
                  let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ComputeClientError.decoding("Registration must be a JSON object.")
            }
            var payload: [String: JSONValue] = [:]
            for (key, value) in object {
                switch value {
                case let s as String: payload[key] = .string(s)
                case let n as NSNumber:
                    if CFGetTypeID(n) == CFBooleanGetTypeID() { payload[key] = .bool(n.boolValue) }
                    else { payload[key] = .number(n.doubleValue) }
                case let a as [Any]: payload[key] = .array(a.compactMap { JSONValue.from($0) })
                default: break
                }
            }
            registered = try await ComputeClient.shared.registerNode(payload)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension JSONValue {
    static func from(_ value: Any) -> JSONValue? {
        switch value {
        case let s as String: return .string(s)
        case let n as NSNumber: return .number(n.doubleValue)
        case let a as [Any]: return .array(a.compactMap { from($0) })
        case let d as [String: Any]:
            return .object(d.compactMapValues { from($0) })
        default: return nil
        }
    }
}