import Foundation

/// Transcribes the call while it is recorded (pipeline/live_transcribe.py), so that when it ends
/// only the last minute or two is left for Whisper. Started with the recording, stopped (SIGTERM)
/// before the files are finalised and trimmed. Best effort: anything wrong here only means the
/// whole call is transcribed after it ends, as before. The worker also exits by itself when the
/// call folder gets .recorded or this app goes away.
final class LiveTranscriber {
    let python: URL
    let script: URL
    private(set) var process: Process?

    init(python: URL = URL(fileURLWithPath: Pipeline.python),
         script: URL = URL(fileURLWithPath: Pipeline.script("live_transcribe.py"))) {
        self.python = python
        self.script = script
    }

    var isRunning: Bool { process?.isRunning ?? false }

    func start(dir: URL) {
        stop()
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: python.path), fm.fileExists(atPath: script.path) else {
            Log.write("live transcription not available (no \(script.lastPathComponent) or venv)")
            return
        }
        // Started like every pipeline script (Pipeline.process), with this Python and script.
        let p = Pipeline.process(script.lastPathComponent, [dir.path], path: script.path)
        p.executableURL = python
        p.qualityOfService = .utility   // and it lowers its own priority: the call comes first
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            process = p
        } catch {
            Log.write("could not start live transcription: \(error)")
        }
    }

    func stop() {
        guard let p = process else { return }
        process = nil
        if p.isRunning { p.terminate() }
    }
}
