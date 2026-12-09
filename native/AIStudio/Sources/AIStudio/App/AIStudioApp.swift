import SwiftUI

@main
struct AIStudioApp: App {
    @StateObject private var state = AppState()

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--unit-tests") {
            RemediationUnitTests.runAndExit()
        }
        if args.contains("--self-test") || args.contains("--smoke-chat") {
            SelfTest.runAndExit()
        }
    }

    var body: some Scene {
        WindowGroup("AI Studio", id: "main") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 940, minHeight: 620)
                .task { await state.start() }
        }
        .defaultSize(width: 1180, height: 780)
        .commands { appCommands }

        MenuBarExtra("AI Studio", systemImage: "sparkles") {
            MenuBarView().environmentObject(state)
        }

        Settings {
            SettingsView().environmentObject(state)
        }
    }

    @CommandsBuilder private var appCommands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Chat") { state.workspace = .chat }
                .keyboardShortcut("n", modifiers: .command)
        }
        CommandMenu("AI Studio") {
            Button("Command Palette") {
                NotificationCenter.default.post(name: .aiStudioToggleCommandPalette, object: nil)
            }
            .keyboardShortcut("k", modifiers: .command)
            Button("Refresh Status") { Task { await state.refresh(full: true) } }
                .keyboardShortcut("r", modifiers: .command)
            Button("Unload Studio Models") { Task { await state.unloadAll() } }
                .keyboardShortcut("u", modifiers: [.command, .shift])
            Divider()
            Button("Start Managed Gateway") { Task { _ = await ServiceManager.shared.startGateway(); await state.refresh() } }
            Button("Stop Managed Gateway") { Task { await ServiceManager.shared.stopGateway(); await state.refresh() } }
            Divider()
            Button("Open Outputs Folder") {
                NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory())
                    .appendingPathComponent("AppData/Ai studio/candidate/outputs"))
            }
            Button("Stop Studio Services") { Task { await ServiceManager.shared.stopStudioOwned(); await state.refresh(full: true) } }
        }
    }
}

extension Notification.Name {
    static let aiStudioToggleCommandPalette = Notification.Name("ai.studio.toggleCommandPalette")
}
