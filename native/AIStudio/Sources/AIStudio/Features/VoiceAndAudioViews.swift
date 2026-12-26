import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VoiceStudioView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var runner = JobRunner()
    @State private var text = "Hello. Your private local AI studio is ready."
    @State private var engine = 0
    @State private var voice = "serena"
    @State private var language = "en"

    private let qwenVoices = ["serena", "vivian", "ryan", "aiden", "uncle_fu", "ono_anna", "sohee", "eric", "dylan"]
    private let kokoroVoices = ["af_heart", "af_bella", "af_alloy", "af_aoede", "am_adam"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Voice Studio",
                    subtitle: "On-device neural speech · Qwen3-TTS CustomVoice (expressive) & Kokoro 82M (fast)",
                    symbol: "waveform",
                    colors: [Theme.vizCyan, Theme.vizGreen],
                    badge: engine == 0 ? "Qwen3-TTS" : "Kokoro 82M"
                )
                AnimatedWaveformStrip(
                    colors: [Theme.vizCyan, Theme.vizGreen],
                    isActive: runner.isRunning,
                    label: runner.isRunning ? "SYNTHESIZING…" : "READY · \(voice.uppercased())"
                )

                SectionCard {
                    Text("Text").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    TextEditor(text: $text).font(.system(size: 12.5)).frame(height: 90)
                        .scrollContentBackground(.hidden).padding(7)
                        .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
                    HStack(spacing: 12) {
                        Picker("Engine", selection: $engine) {
                            Text("Qwen3-TTS").tag(0)
                            Text("Kokoro 82M").tag(1)
                        }.frame(width: 190)
                        .onChange(of: engine) { _, value in
                            voice = value == 0 ? "serena" : "af_heart"
                        }
                        Picker("Voice", selection: $voice) {
                            ForEach(engine == 0 ? qwenVoices : kokoroVoices, id: \.self) {
                                Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0)
                            }
                        }.frame(width: 155)
                        Picker("Language", selection: $language) {
                            Text("English").tag("en"); Text("Hindi").tag("hi")
                            Text("Marathi").tag("mr"); Text("Tamil").tag("ta")
                        }.frame(width: 150)
                        Spacer()
                        Button("Generate") {
                            let payload = TTSPayload(text: text, voice: voice, lang_code: language)
                            Task {
                                await runner.submit(capability: "tts",
                                                    model: engine == 0 ? "qwen3-tts" : "kokoro",
                                                    payload: payload)
                            }
                        }.buttonStyle(GoldButtonStyle())
                        .disabled(text.isEmpty || runner.isRunning)
                    }
                    JobStatusLine(runner: runner) { runner.cancel() }
                    Text("Only English pronunciation has been verified; other languages are selectable but untested.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }

                if let url = runner.outputFileURL, OutputKind.isAudio(url.lastPathComponent) {
                    SectionCard(title: "Output") {
                        AudioPlayerView(url: url)
                        Text(url.path).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                    }
                }
                if let error = runner.error { ErrorBanner(message: error) }

                SectionModelDownloadCard(category: .voice) {
                    Task { await state.refresh(full: true) }
                }

                SectionCard(title: "Recent studio audio") {
                    let audio = state.outputs.filter { $0.group == "audio" && OutputKind.isAudio($0.name) }.prefix(10)
                    if audio.isEmpty {
                        Text("No audio yet.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(Array(audio)) { item in
                            HStack {
                                Text(item.name).font(.system(size: 12)).lineLimit(1)
                                Spacer()
                                Button("Play") {
                                    NSWorkspace.shared.open(StudioFiles.outputs
                                        .appendingPathComponent("audio").appendingPathComponent(item.name))
                                }.buttonStyle(.borderless).font(.system(size: 11.5))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
    }
}

struct TranscriptionView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var runner = JobRunner()
    @State private var audioPath = ""
    @State private var language = "en"
    @State private var transcript = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Transcription Studio",
                    subtitle: "Local Whisper Large V3 Turbo ASR · private on-device speech-to-text",
                    symbol: "text.bubble.fill",
                    colors: [Theme.vizGreen, Theme.vizBlue],
                    badge: "Whisper V3 Turbo"
                )
                AnimatedWaveformStrip(
                    colors: [Theme.vizGreen, Theme.vizBlue],
                    isActive: runner.isRunning,
                    label: runner.isRunning ? "TRANSCRIBING…" : "LANG · \(language.uppercased())"
                )

                SectionCard {
                    HStack(spacing: 10) {
                        Picker("Audio", selection: $audioPath) {
                            Text("Select a studio audio file").tag("")
                            ForEach(state.outputs.filter { ($0.group == "audio" || $0.group == "music") && OutputKind.isAudio($0.name) }) { item in
                                Text("\(item.group ?? "audio")/\(item.name)").tag(StudioFiles.outputs
                                    .appendingPathComponent(item.group ?? "audio").appendingPathComponent(item.name).path)
                            }
                        }.frame(maxWidth: 320)
                        Button("Import…") { importAudio() }.buttonStyle(QuietButtonStyle())
                        Picker("Language", selection: $language) {
                            Text("English").tag("en"); Text("Hindi").tag("hi")
                            Text("Marathi").tag("mr"); Text("Tamil").tag("ta")
                        }.frame(width: 165)
                        Spacer()
                        Button("Transcribe") {
                            let payload = STTPayload(audio: audioPath, language: language)
                            Task { await runner.submit(capability: "stt", model: "whisper", payload: payload) }
                        }.buttonStyle(GoldButtonStyle())
                        .disabled(audioPath.isEmpty || runner.isRunning)
                    }
                    JobStatusLine(runner: runner) { runner.cancel() }
                    Text("Only English transcription has been verified. Other languages are untested.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }

                if !transcript.isEmpty {
                    SectionCard(title: "Transcript") {
                        TextEditor(text: $transcript).font(.system(size: 13)).frame(minHeight: 160)
                            .scrollContentBackground(.hidden).padding(8)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
                        HStack {
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(transcript, forType: .string)
                            }.buttonStyle(QuietButtonStyle())
                            Button("Export…") { exportTranscript() }.buttonStyle(QuietButtonStyle())
                            Spacer()
                        }
                    }
                }
                if let error = runner.error { ErrorBanner(message: error) }

                SectionModelDownloadCard(category: .transcription) {
                    Task { await state.refresh(full: true) }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .onChange(of: runner.job?.state) { _, value in
            if value == "COMPLETED", let text = runner.outputText { transcript = text }
        }
    }

    private func importAudio() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if StudioFiles.isInsideOutputs(url.path) {
            audioPath = url.path
        } else if let copied = try? StudioFiles.copyIntoOutputs(url, group: "audio") {
            audioPath = copied.path
            Task { await state.refresh(full: true) }
        }
    }

    private func exportTranscript() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "transcript.txt"
        if panel.runModal() == .OK, let url = panel.url {
            try? transcript.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

struct MusicStudioView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var runner = JobRunner()
    @State private var caption = "lo-fi instrumental, warm piano, soft vinyl noise, 80 bpm"
    @State private var duration = 15
    @State private var steps = 8

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Music Studio",
                    subtitle: "ACE-Step 1.5 Turbo MLX · local instrumental generation on loopback :8001",
                    symbol: "music.note",
                    colors: [Theme.vizRose, Theme.vizPurple],
                    badge: state.musicOn ? "ENGINE LIVE" : "STANDBY"
                )
                AnimatedWaveformStrip(
                    colors: [Theme.vizRose, Theme.vizPurple],
                    isActive: runner.isRunning,
                    label: runner.isRunning ? "COMPOSING \(duration)s…" : (state.musicOn ? "ACE-STEP :8001 READY" : "START ENGINE TO COMPOSE")
                )

                SectionCard(title: "Engine") {
                    HStack(spacing: 10) {
                        StatusPill(text: state.musicOn ? "RUNNING" : "STOPPED",
                                   color: state.musicOn ? Theme.success : Theme.textSecondary)
                        Text(state.musicOn
                             ? "Models are loaded; generation is ready."
                             : "Starting loads several GB. The runtime stays stopped until you ask for it.")
                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Button(state.musicOn ? "Stop engine" : "Start engine") {
                            Task {
                                if state.musicOn { await ServiceManager.shared.stopMusic() }
                                else { _ = await ServiceManager.shared.startMusic() }
                                await state.refresh()
                            }
                        }.buttonStyle(QuietButtonStyle())
                    }
                }

                SectionCard(title: "Generate", subtitle: "Original instrumental only") {
                    Text("Style").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    TextEditor(text: $caption).font(.system(size: 13)).frame(height: 60)
                        .scrollContentBackground(.hidden).padding(7)
                        .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
                    HStack(spacing: 8) {
                        Button("Short") { duration = 10; steps = 8 }
                        Button("Standard") { duration = 20; steps = 12 }
                        Button("High") { duration = 30; steps = 20 }
                    }.buttonStyle(QuietButtonStyle())
                    HStack(spacing: 14) {
                        Stepper("Duration \(duration)s", value: $duration, in: 3...60, step: 1)
                        Stepper("Steps \(steps)", value: $steps, in: 1...50)
                        Spacer()
                        Button("Generate") {
                            let payload = MusicPayload(caption: caption, duration: duration, steps: steps, lyrics: nil)
                            Task { await runner.submit(capability: "music", model: "ace-step-1.5", payload: payload) }
                        }.buttonStyle(GoldButtonStyle())
                        .disabled(caption.isEmpty || runner.isRunning || !state.musicOn)
                    }
                    if !state.musicOn {
                        Text("Start the music engine above to enable generation. The engine stays stopped at launch to conserve RAM.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.warning)
                    }
                    JobStatusLine(runner: runner) { runner.cancel() }
                    if runner.isRunning {
                        Text("First generation includes model warm-up; no fabricated percentage is shown.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                }

                if let url = runner.outputFileURL, OutputKind.isAudio(url.lastPathComponent) {
                    SectionCard(title: "Track") { AudioPlayerView(url: url) }
                }
                if let error = runner.error { ErrorBanner(message: error) }

                SectionModelDownloadCard(category: .music) {
                    Task { await state.refresh(full: true) }
                }

                SectionCard(title: "History") {
                    let tracks = state.outputs.filter { $0.group == "music" && OutputKind.isAudio($0.name) }
                    if tracks.isEmpty {
                        Text("No tracks yet.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(tracks) { item in
                            HStack {
                                Text(item.name).font(.system(size: 12))
                                Spacer()
                                Button("Play") {
                                    NSWorkspace.shared.open(StudioFiles.outputs
                                        .appendingPathComponent("music").appendingPathComponent(item.name))
                                }.buttonStyle(.borderless).font(.system(size: 11.5))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
    }
}

struct AudioEditorView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var runner = JobRunner()
    @State private var op = "normalize"
    @State private var input = ""
    @State private var format = "mp3"
    @State private var rate = 44100
    @State private var at = 5
    @State private var mergeSecond = ""

    private let ops = ["normalize", "trim", "denoise", "split", "resample", "convert", "extract", "waveform", "merge"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Audio Editor",
                    subtitle: "Nine verified FFmpeg operations · non-destructive processing inside outputs/",
                    symbol: "slider.vertical.3",
                    colors: [Theme.vizCyan, Theme.vizAmber],
                    badge: op.uppercased()
                )
                AnimatedWaveformStrip(
                    colors: [Theme.vizCyan, Theme.vizAmber],
                    isActive: runner.isRunning,
                    label: "FFMPEG · \(op.uppercased())"
                )

                SectionCard {
                    HStack(spacing: 12) {
                        Picker("Operation", selection: $op) {
                            ForEach(ops, id: \.self) { Text($0).tag($0) }
                        }.frame(width: 190)
                        Picker("Input", selection: $input) {
                            Text("Select a studio file").tag("")
                            ForEach(state.outputs.filter {
                                ($0.group == "audio" || $0.group == "music" || $0.group == "video") &&
                                (OutputKind.isAudio($0.name) || OutputKind.isVideo($0.name))
                            }) { item in
                                Text("\(item.group ?? "audio")/\(item.name)").tag(StudioFiles.outputs
                                    .appendingPathComponent(item.group ?? "audio")
                                    .appendingPathComponent(item.name).path)
                            }
                        }.frame(maxWidth: 300)
                        Button("Import…") { importFile() }.buttonStyle(QuietButtonStyle())
                    }
                    HStack(spacing: 14) {
                        if op == "convert" {
                            Picker("Format", selection: $format) {
                                Text("mp3").tag("mp3"); Text("wav").tag("wav")
                                Text("flac").tag("flac"); Text("m4a").tag("m4a")
                            }.frame(width: 130)
                        }
                        if op == "resample" {
                            Picker("Rate", selection: $rate) {
                                Text("22050").tag(22050); Text("44100").tag(44100); Text("48000").tag(48000)
                            }.frame(width: 130)
                        }
                        if op == "split" {
                            Stepper("Split at \(at)s", value: $at, in: 1...600)
                        }
                        if op == "merge" {
                            Picker("Second file", selection: $mergeSecond) {
                                Text("Select").tag("")
                                ForEach(state.outputs.filter { ($0.group == "audio" || $0.group == "music") && OutputKind.isAudio($0.name) }) { item in
                                    Text("\(item.group ?? "audio")/\(item.name)").tag(StudioFiles.outputs
                                        .appendingPathComponent(item.group ?? "audio").appendingPathComponent(item.name).path)
                                }
                            }.frame(maxWidth: 240)
                        }
                        Spacer()
                        Button("Run") {
                            var payload = AudioOpPayload(op: op, input: input, format: nil, rate: nil, at: nil, inputs: nil)
                            if op == "convert" { payload.format = format }
                            if op == "resample" { payload.rate = rate }
                            if op == "split" { payload.at = at }
                            if op == "merge" { payload.inputs = [input, mergeSecond]; payload.input = nil }
                            Task { await runner.submit(capability: "audio_op", payload: payload) }
                        }.buttonStyle(GoldButtonStyle())
                        .disabled(input.isEmpty || runner.isRunning || (op == "merge" && mergeSecond.isEmpty))
                    }
                    JobStatusLine(runner: runner) { runner.cancel() }
                }

                if let url = runner.outputFileURL {
                    SectionCard(title: "Result") {
                        if OutputKind.isAudio(url.lastPathComponent) {
                            AudioPlayerView(url: url)
                        } else if OutputKind.isImage(url.lastPathComponent) {
                            AsyncImageFile(url: url, maxHeight: 260)
                        }
                        Text(url.path).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                    }
                }
                if let error = runner.error { ErrorBanner(message: error) }
            }
            .padding(20)
        }
        .background(Color.clear)
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let group = OutputKind.isVideo(url.lastPathComponent) ? "video" : "audio"
        if StudioFiles.isInsideOutputs(url.path) {
            input = url.path
        } else if let copied = try? StudioFiles.copyIntoOutputs(url, group: group) {
            input = copied.path
            Task { await state.refresh(full: true) }
        }
    }
}
