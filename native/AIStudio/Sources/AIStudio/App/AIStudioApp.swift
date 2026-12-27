import AppKit
import Darwin
import SwiftUI

final class AIStudioAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            await MCPToolBridge.shared.stopAll()
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 2.0)
        ColabMCPClient.shared.stop()
    }
}

@main
struct AIStudioApp: App {
    @NSApplicationDelegateAdaptor(AIStudioAppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    init() {
        // Prevent any closed child-process pipe or socket from terminating the app with SIGPIPE (exit 141).
        signal(SIGPIPE, SIG_IGN)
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
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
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
                NSWorkspace.shared.open(StudioPaths.outputsRoot)
            }
            Button("Stop Studio Services") { Task { await ServiceManager.shared.stopStudioOwned(); await state.refresh(full: true) } }
        }
    }
}

extension Notification.Name {
    static let aiStudioToggleCommandPalette = Notification.Name("ai.studio.toggleCommandPalette")
}
