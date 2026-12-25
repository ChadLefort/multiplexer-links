import Foundation

/// Where links open. Programs that write links may read and change the same setting.
public enum LinkSetting: String, CaseIterable, Identifiable, Sendable {
  case auto
  case rex
  case herdr
  case tmux
  case off

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .auto: "Auto"
    case .rex: "Rex"
    case .herdr: "Herdr"
    case .tmux: "tmux"
    case .off: "Off"
    }
  }

  public var detail: String {
    switch self {
    case .auto:
      "Links open in the multiplexer they name. Other links, and files from Finder, open in whichever is running: Rex, then tmux, then Herdr."
    case .rex: "Links that name no multiplexer, and files from Finder, open in a new Rex tab."
    case .herdr: "Links that name no multiplexer, and files from Finder, open in a new Herdr tab."
    case .tmux: "Links that name no multiplexer, and files from Finder, open in a new tmux window."
    case .off: "Programs that check this setting write plain file links instead. Files from Finder open in whichever multiplexer is running."
    }
  }

  /// The multiplexer this setting names, if it names one.
  public var multiplexer: Multiplexer? { Multiplexer(rawValue: rawValue) }
}

public struct Config: Equatable, Sendable {
  public var multiplexer: LinkSetting
  /// Hostnames that links may come from, mapped to the SSH host or Rex host label to reach them.
  public var remoteHosts: [String: String]

  public init(multiplexer: LinkSetting = .auto, remoteHosts: [String: String] = [:]) {
    self.multiplexer = multiplexer
    self.remoteHosts = Dictionary(uniqueKeysWithValues: remoteHosts.map { ($0.key.lowercased(), $0.value) })
  }

  public static var defaultURL: URL {
    if let path = ProcessInfo.processInfo.environment["MULTIPLEXER_LINKS_CONFIG"], !path.isEmpty {
      return URL(fileURLWithPath: path)
    }

    return FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/multiplexer-links/config.json")
  }

  public static func load(from url: URL = defaultURL) throws -> Config {
    let object = try readObject(url)
    let raw = object["multiplexer"] as? String ?? LinkSetting.auto.rawValue
    guard let multiplexer = LinkSetting(rawValue: raw) else {
      throw LinkError.invalidValue("Unknown multiplexer in \(url.path): \(raw)")
    }

    return Config(multiplexer: multiplexer, remoteHosts: object["remoteHosts"] as? [String: String] ?? [:])
  }

  /// Writes this config, keeping any other keys already in the file.
  public func save(to url: URL = defaultURL) throws {
    var object = try Self.readObject(url)
    object["multiplexer"] = multiplexer.rawValue
    object["remoteHosts"] = remoteHosts

    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    data.append(0x0a)
    try data.write(to: url, options: .atomic)
  }

  private static func readObject(_ url: URL) throws -> [String: Any] {
    guard let data = try? Data(contentsOf: url) else { return [:] }
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw LinkError.invalidValue("\(url.path) isn't a JSON object")
    }

    return object
  }
}
