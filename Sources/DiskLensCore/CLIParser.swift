import Foundation

public enum CLICommand: Equatable, Sendable {
    case help
    case version
    case scan(fixture: Bool)
    case brewPreview(fixture: Bool)
    case brewClean(fixture: Bool)
    case trash(path: String)
}

public struct CLIParseError: Error, Equatable, Sendable, LocalizedError {
    public let code: String
    public let message: String
    public let exitCode: Int32

    public init(code: String, message: String, exitCode: Int32 = 2) {
        self.code = code
        self.message = message
        self.exitCode = exitCode
    }

    public var errorDescription: String? { message }
}

public enum CLIParser {
    public static func parse(_ args: [String]) throws -> CLICommand {
        guard let command = args.first else {
            throw CLIParseError(
                code: "missing_command",
                message: "명령이 필요합니다. --help로 사용법을 확인하세요.",
                exitCode: 2
            )
        }

        let rest = Array(args.dropFirst())

        switch command {
        case "--help", "-h":
            guard rest.isEmpty else {
                throw CLIParseError(
                    code: "invalid_argument",
                    message: "\(command) 명령은 추가 인자를 받지 않습니다: \(rest[0])",
                    exitCode: 2
                )
            }
            return .help

        case "--version", "-v":
            guard rest.isEmpty else {
                throw CLIParseError(
                    code: "invalid_argument",
                    message: "\(command) 명령은 추가 인자를 받지 않습니다: \(rest[0])",
                    exitCode: 2
                )
            }
            return .version

        case "scan":
            let parsed = try parseOptions(rest, allowedFlags: ["--fixture"], allowedValueOptions: [])
            return .scan(fixture: parsed.flags.contains("--fixture"))

        case "brew-preview":
            let parsed = try parseOptions(rest, allowedFlags: ["--fixture"], allowedValueOptions: [])
            return .brewPreview(fixture: parsed.flags.contains("--fixture"))

        case "brew-clean":
            let parsed = try parseOptions(rest, allowedFlags: ["--fixture"], allowedValueOptions: ["--confirm"])
            guard parsed.values["--confirm"] == "yes" else {
                throw CLIParseError(
                    code: "confirmation_required",
                    message: "--confirm yes 인자가 필요합니다.",
                    exitCode: 2
                )
            }
            return .brewClean(fixture: parsed.flags.contains("--fixture"))

        case "trash":
            let parsed = try parseOptions(rest, allowedFlags: [], allowedValueOptions: ["--path", "--confirm"])
            guard let targetPath = parsed.values["--path"] else {
                throw CLIParseError(
                    code: "missing_path",
                    message: "--path <절대경로> 인자가 필요합니다.",
                    exitCode: 2
                )
            }
            guard targetPath.hasPrefix("/") else {
                throw CLIParseError(
                    code: "invalid_argument",
                    message: "절대 경로만 지원합니다: \(targetPath)",
                    exitCode: 2
                )
            }
            guard parsed.values["--confirm"] == "yes" else {
                throw CLIParseError(
                    code: "confirmation_required",
                    message: "--confirm yes 인자가 필요합니다.",
                    exitCode: 2
                )
            }
            return .trash(path: targetPath)

        default:
            throw CLIParseError(
                code: "unknown_command",
                message: "알 수 없는 명령: \(command)",
                exitCode: 2
            )
        }
    }

    private static func parseOptions(
        _ tokens: [String],
        allowedFlags: Set<String>,
        allowedValueOptions: Set<String>
    ) throws -> (flags: Set<String>, values: [String: String]) {
        var seenFlags: Set<String> = []
        var seenValues: [String: String] = [:]
        var index = 0

        while index < tokens.count {
            let token = tokens[index]
            if allowedFlags.contains(token) {
                guard !seenFlags.contains(token) else {
                    throw CLIParseError(
                        code: "invalid_argument",
                        message: "중복된 옵션입니다: \(token)",
                        exitCode: 2
                    )
                }
                seenFlags.insert(token)
                index += 1
            } else if allowedValueOptions.contains(token) {
                guard seenValues[token] == nil else {
                    throw CLIParseError(
                        code: "invalid_argument",
                        message: "중복된 옵션입니다: \(token)",
                        exitCode: 2
                    )
                }
                guard index + 1 < tokens.count else {
                    throw CLIParseError(
                        code: "invalid_argument",
                        message: "옵션 값이 필요합니다: \(token)",
                        exitCode: 2
                    )
                }
                let value = tokens[index + 1]
                guard !value.isEmpty, !value.hasPrefix("-") else {
                    throw CLIParseError(
                        code: "invalid_argument",
                        message: "유효하지 않은 옵션 값입니다 (\(token)): \(value.isEmpty ? "<빈 문자열>" : value)",
                        exitCode: 2
                    )
                }
                seenValues[token] = value
                index += 2
            } else if token.hasPrefix("-") {
                throw CLIParseError(
                    code: "invalid_argument",
                    message: "지원하지 않는 옵션입니다: \(token)",
                    exitCode: 2
                )
            } else {
                throw CLIParseError(
                    code: "invalid_argument",
                    message: "예상하지 못한 인자입니다: \(token)",
                    exitCode: 2
                )
            }
        }

        return (seenFlags, seenValues)
    }
}
