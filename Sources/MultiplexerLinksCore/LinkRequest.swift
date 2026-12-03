import Foundation

public enum Multiplexer: String, CaseIterable, Sendable {
  case rex
  case herdr
  case tmux
}

public enum LinkAction: String, Sendable {
  /// Opens the file in Neovim in a new multiplexer tab.
  case nvim
  /// Opens the file with its default macOS app.
  case open
  /// Older Pretty links name image opens separately; they behave like `open`.
  case image
}

public struct LinkRequest: Equatable, Sendable {
  public var action: LinkAction
  public var multiplexer: Multiplexer?
  public var path: String
  public var line: Int?
  public var host: String?
  /// Rex session ID or tmux session target.
  public var session: String?
  /// Herdr workspace ID.
  public var workspace: String?
  /// Herdr or tmux socket path.
  public var socket: String?
  /// tmux pane ID, such as %3, used to place the new window beside it.
  public var pane: String?

  public init(
    action: LinkAction,
    multiplexer: Multiplexer? = nil,
    path: String,
    line: Int? = nil,
    host: String? = nil,
    session: String? = nil,
    workspace: String? = nil,
    socket: String? = nil,
    pane: String? = nil
  ) {
    self.action = action
    self.multiplexer = multiplexer
    self.path = path
    self.line = line
    self.host = host
    self.session = session
    self.workspace = workspace
    self.socket = socket
    self.pane = pane
  }
}

public enum LinkError: Error, Equatable, CustomStringConvertible {
  case invalidURL(String)
  case invalidValue(String)
  case hostNotAllowed(String)
  case commandFailed(String)
  case missingTool(String)

  public var description: String {
    switch self {
    case .invalidURL(let message), .invalidValue(let message), .commandFailed(let message):
      message
    case .hostNotAllowed(let host):
      "Remote host is not allowed: \(host). Add it to remoteHosts in ~/.config/multiplexer-links/config.json."
    case .missingTool(let name):
      "Unable to find \(name)."
    }
  }
}

public let urlScheme = "multiplexer-links"

private let idPattern = #"[A-Za-z0-9:_$@.-]+"#
private let panePattern = #"%[0-9]+"#
private let socketPattern = #"/[A-Za-z0-9._/ -]+"#

extension LinkRequest {
  public init(url: URL) throws {
    guard url.scheme == urlScheme,
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      let host = components.host,
      let action = LinkAction(rawValue: host)
    else {
      throw LinkError.invalidURL("Unsupported Multiplexer Links URL: \(url.absoluteString)")
    }

    var query: [String: String] = [:]
    for item in components.queryItems ?? [] {
      if let value = item.value, !value.isEmpty { query[item.name] = value }
    }

    guard let path = query["path"] else { throw LinkError.invalidURL("The link has no path") }

    var multiplexer: Multiplexer?
    if let raw = query["mux"] {
      guard let parsed = Multiplexer(rawValue: raw) else {
        throw LinkError.invalidValue("Unknown multiplexer: \(raw)")
      }
      multiplexer = parsed
    }

    let line = query["line"].flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }

    self.init(
      action: action,
      multiplexer: multiplexer,
      path: path,
      line: line,
      host: query["host"],
      session: try Self.validated(query["session"], idPattern, "session"),
      workspace: try Self.validated(query["workspace"], idPattern, "workspace"),
      socket: try Self.validated(query["socket"], socketPattern, "socket"),
      pane: try Self.validated(query["pane"], panePattern, "pane")
    )
  }

  private static func validated(
    _ value: String?, _ pattern: String, _ name: String
  ) throws -> String? {
    guard let value else { return nil }
    guard (try? Regex(pattern).wholeMatch(in: value)) != nil else {
      throw LinkError.invalidValue("The link has an invalid \(name)")
    }

    return value
  }
}
