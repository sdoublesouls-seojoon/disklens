import Foundation
import DiskLensCore

private let cliVersion = "0.2.0"

private struct SuccessEnvelope<T: Encodable>: Encodable {
    let ok = true
    let status: String
    let result: T
}

private struct ErrorEnvelope: Encodable {
    struct Payload: Encodable {
        let code: String
        let message: String
    }
    let ok = false
    let error: Payload
}

private func writeJSON<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) {
        print(text)
    }
}

private func fail(code: String, message: String, exitCode: Int32 = 1) -> Never {
    writeJSON(ErrorEnvelope(error: .init(code: code, message: message)))
    fputs("error: \(code)\n", stderr)
    exit(exitCode)
}

private func printHelp() {
    print("""
    disklens-cli \(cliVersion)

    사용법:
      disklens-cli scan [--fixture]
      disklens-cli brew-preview [--fixture]
      disklens-cli brew-clean --confirm yes [--fixture]
      disklens-cli trash --path <절대경로> --confirm yes
      disklens-cli --help
      disklens-cli --version
    """)
}

let args = Array(CommandLine.arguments.dropFirst())
let parsedCommand: CLICommand
do {
    parsedCommand = try CLIParser.parse(args)
} catch let err as CLIParseError {
    fail(code: err.code, message: err.message, exitCode: err.exitCode)
} catch {
    fail(code: "invalid_argument", message: error.localizedDescription, exitCode: 2)
}

switch parsedCommand {
case .help:
    printHelp()
    exit(0)

case .version:
    writeJSON(SuccessEnvelope(status: "ok", result: ["version": cliVersion]))
    exit(0)

case .scan(let useFixture):
    let snap = useFixture ? FixtureData.sampleSnapshot() : DiskScanner.scan()
    writeJSON(SuccessEnvelope(status: "scanned", result: snap))

case .brewPreview(let useFixture):
    let items: [BrewItem]
    if useFixture {
        items = FixtureData.sampleSnapshot().brewItems
    } else {
        do {
            items = try DiskScanner.brewPreviewThrowing()
        } catch let err as DiskLensError {
            fail(code: err.code, message: err.localizedDescription)
        } catch {
            fail(code: "command_failed", message: error.localizedDescription)
        }
    }
    struct BrewPreviewResult: Encodable {
        let count: Int
        let totalBytes: Int64
        let items: [BrewItem]
    }
    let total = items.reduce(0) { $0 + $1.bytes }
    writeJSON(SuccessEnvelope(status: "preview", result: BrewPreviewResult(count: items.count, totalBytes: total, items: items)))

case .brewClean(let useFixture):
    if useFixture {
        let sample = FixtureData.sampleSnapshot().brewItems
        let total = sample.reduce(Int64(0)) { $0 + $1.bytes }
        let summary = BrewCleanSummary(
            changed: true,
            fixture: true,
            removedCount: sample.count,
            reclaimedBytes: total,
            warning: nil
        )
        writeJSON(SuccessEnvelope(status: "cleaned", result: summary))
    } else {
        do {
            let summary = try DiskScanner.performBrewClean()
            writeJSON(SuccessEnvelope(status: "cleaned", result: summary))
        } catch let err as DiskLensError {
            fail(code: err.code, message: err.localizedDescription)
        } catch {
            fail(code: "command_failed", message: error.localizedDescription)
        }
    }

case .trash(let targetPath):
    struct TrashResult: Encodable {
        let changed: Bool
        let movedTo: String
    }
    do {
        let movedTo = try DiskScanner.moveToTrash(path: targetPath)
        writeJSON(SuccessEnvelope(status: "trashed", result: TrashResult(changed: true, movedTo: movedTo)))
    } catch let err as DiskLensError {
        let code: Int32 = if case .invalidArgument = err { 2 } else { 1 }
        fail(code: err.code, message: err.localizedDescription, exitCode: code)
    } catch {
        fail(code: "trash_failed", message: error.localizedDescription)
    }
}
