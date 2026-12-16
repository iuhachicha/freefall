import CLocalSandbox
import Foundation
import FreefallClient
import FreefallCore

enum LocalEdition {
    #if FREEFALL_LOCAL
    static let enabled = true
    #else
    static let enabled = false
    #endif

    static let model = "gemma4:e2b-it-q4_K_M"
    static let modelName = "Gemma 4 E2B"
    static let speechModel = "parakeet:v3"
    static let runtimePort = 11439
    static let brainURL = "ws://127.0.0.1:8769/v1/session"
    static let dataNotice = "Gemma processes your requests and screen on this Mac. Parakeet turns your voice into text on this Mac."

    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Freefall Local", isDirectory: true)
    static let modes: [InputMode] = [.guide, .dryRun]
    private static let runtimeExecutable = support.appendingPathComponent("runtime/ollama")
    private static let modelDirectory = support.appendingPathComponent("models/ollama")
    private static var runtime: Process?

    static func restrictNetwork() -> Bool { freefall_restrict_to_loopback() == 0 }

    static func configure(_ brain: BrainProcess) -> Bool {
        guard let data = try? Data(contentsOf: support.appendingPathComponent("brain.json")),
              let install = try? JSONDecoder().decode(BrainLaunch.Install.self, from: data),
              let python = install.python, FileManager.default.isExecutableFile(atPath: python),
              Bundle.main.url(forResource: "local-brain", withExtension: "toml") != nil else { return false }
        brain.install = install
        brain.logURL = support.appendingPathComponent("brain.log")
        brain.baseEnvironment = [
            "PATH": "/usr/bin:/bin",
            "FREEFALL_DATA_DIR": support.path,
            "FREEFALL_MODELS_DIR": support.appendingPathComponent("models/voice").path,
        ]
        return true
    }

    static func startRuntime() -> String? {
        if runtime?.isRunning == true { return nil }
        let manifest = modelDirectory.appendingPathComponent("manifests/registry.ollama.ai/library/gemma4/e2b-it-q4_K_M")
        guard FileManager.default.fileExists(atPath: manifest.path) else {
            return "Gemma 4 is still missing. Complete the Freefall Local installation, then retry."
        }
        guard FileManager.default.isExecutableFile(atPath: runtimeExecutable.path) else {
            return "The local model runtime is missing. Run the Freefall Local installer again."
        }
        guard !BrainProcess.listening(host: "127.0.0.1", port: runtimePort) else {
            return "Another process is using port \(runtimePort). Freefall Local only connects to the model runtime it starts."
        }
        let process = Process()
        process.executableURL = runtimeExecutable
        process.arguments = ["serve"]
        process.environment = [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "PATH": "/usr/bin:/bin",
            "OLLAMA_HOST": "127.0.0.1:\(runtimePort)",
            "OLLAMA_MODELS": modelDirectory.path,
            "OLLAMA_NO_CLOUD": "1",
            "OLLAMA_CONTEXT_LENGTH": "8192",
        ]
        let log = support.appendingPathComponent("ollama.log")
        FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let logHandle = (try? FileHandle(forWritingTo: log)) ?? FileHandle.nullDevice
        process.standardOutput = logHandle
        process.standardError = logHandle
        do {
            try process.run()
            runtime = process
            return nil
        } catch {
            return "The local model could not start: \(error.localizedDescription)"
        }
    }

    static func stopRuntime() {
        if let runtime, runtime.isRunning { runtime.terminate() }
        runtime = nil
    }
}
