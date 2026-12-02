import Foundation
import AppKit

let arguments = CommandLine.arguments
if arguments.count >= 3 && ["--transcribe", "--clean"].contains(arguments[1]) {
    Task { @MainActor in
        do {
            let service = LocalServices()
            let text: String
            if arguments[1] == "--transcribe" {
                text = try await service.transcribe(URL(fileURLWithPath: arguments[2]))
            } else {
                text = try await service.clean(arguments[2])
            }
            print(text)
            exit(0)
        } catch {
            fputs("\(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
    dispatchMain()
} else {
    MainActor.assumeIsolated {
        let application = NSApplication.shared
        let controller = AppController()
        application.delegate = controller
        application.run()
    }
}
