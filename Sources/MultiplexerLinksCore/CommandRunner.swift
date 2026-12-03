import Foundation

public protocol CommandRunner {
  /// Runs argv[0] with the remaining arguments and returns its standard output.
  @discardableResult
  func run(_ argv: [String], environment: [String: String]) throws -> Data
}

extension CommandRunner {
  @discardableResult
  public func run(_ argv: [String]) throws -> Data {
    try run(argv, environment: [:])
  }
}

public struct ProcessRunner: CommandRunner {
  public init() {}

  public func run(_ argv: [String], environment: [String: String]) throws -> Data {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: argv[0])
    process.arguments = Array(argv.dropFirst())
    process.environment = ProcessInfo.processInfo.environment
      .merging(["PATH": searchPath], uniquingKeysWith: { $1 })
      .merging(environment, uniquingKeysWith: { $1 })

    let output = Pipe()
    let errors = Pipe()
    process.standardOutput = output
    process.standardError = errors
    try process.run()

    let data = output.fileHandleForReading.readDataToEndOfFile()
    let errorData = errors.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
      let message = String(decoding: errorData.isEmpty ? data : errorData, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      throw LinkError.commandFailed(
        message.isEmpty ? "\(argv[0]) exited with \(process.terminationStatus)" : message)
    }

    return data
  }
}

let home = FileManager.default.homeDirectoryForCurrentUser.path

/// Apps launched by macOS get a minimal PATH, so add the usual tool locations.
let searchPath = [
  "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
  ProcessInfo.processInfo.environment["PATH"] ?? "",
].joined(separator: ":")

public struct ToolLocator: Sendable {
  public var overrides: [String: String]

  public init(overrides: [String: String] = [:]) {
    self.overrides = overrides
  }

  private static let candidates: [String: [String]] = [
    "rex": [
      "\(home)/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
    ],
    "herdr": ["\(home)/development/herdr/target/release/herdr"],
  ]

  public func path(for name: String) throws -> String {
    if let override = overrides[name] { return override }

    let directories = searchPath.split(separator: ":").map { "\($0)/\(name)" }
    for candidate in (Self.candidates[name] ?? []) + directories
    where FileManager.default.isExecutableFile(atPath: candidate) {
      return candidate
    }

    throw LinkError.missingTool(name)
  }
}

private let bareBytes = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@%+:,./_-".utf8)

/// Quotes one word for sh, bash, zsh and fish. It works on bytes because a combining mark
/// after ' would hide the quote from Character matching while the shell still sees it.
/// fish reads \\ and \' as escapes inside single quotes, so both stay outside them.
func shellQuote(_ value: String) -> String {
  if !value.isEmpty, value.utf8.allSatisfy(bareBytes.contains) { return value }

  var quoted: [UInt8] = [UInt8(ascii: "'")]
  for byte in value.utf8 {
    switch byte {
    case UInt8(ascii: "'"): quoted += Array(#"'\''"#.utf8)
    case UInt8(ascii: "\\"): quoted += Array(#"'\\'"#.utf8)
    default: quoted.append(byte)
    }
  }
  quoted.append(UInt8(ascii: "'"))

  return String(decoding: quoted, as: UTF8.self)
}

func shellJoin(_ argv: [String]) -> String {
  argv.map(shellQuote).joined(separator: " ")
}
