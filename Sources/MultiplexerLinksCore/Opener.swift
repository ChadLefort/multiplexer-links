import CryptoKit
import Foundation
import UniformTypeIdentifiers

public struct Opener {
  public var config: Config
  public var runner: CommandRunner
  public var tools: ToolLocator
  public var localHostname: String
  public var cacheDirectory: URL

  public init(
    config: Config,
    runner: CommandRunner = ProcessRunner(),
    tools: ToolLocator = ToolLocator(),
    localHostname: String = Opener.systemHostname(),
    cacheDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Library/Caches/Multiplexer Links/remote-files")
  ) {
    self.config = config
    self.runner = runner
    self.tools = tools
    self.localHostname = localHostname
    self.cacheDirectory = cacheDirectory
  }

  /// Handles a link and returns the multiplexer it opened in, if any.
  @discardableResult
  public func handle(_ request: LinkRequest) throws -> Multiplexer? {
    let remote = try remoteHost(for: request.host)

    switch request.action {
    case .open, .image:
      try openWithDefaultApp(request.path, remote: remote)
      return nil
    case .nvim:
      let multiplexer = request.multiplexer ?? defaultMultiplexer()
      let target = try editorTarget(request.path, remote: remote)
      try openEditor(multiplexer, target: target, line: request.line, request: request, remote: remote)
      return multiplexer
    }
  }

  /// Opens a file from Finder in the default multiplexer on this Mac.
  @discardableResult
  public func openFile(_ rawPath: String) throws -> Multiplexer {
    let path = try localFile(rawPath)
    let multiplexer = defaultMultiplexer()
    try openEditor(
      multiplexer, target: try EditorTarget(path: path, isDirectory: false), line: nil,
      request: LinkRequest(action: .nvim, path: path), remote: nil)

    return multiplexer
  }

  /// The chosen multiplexer, or for Auto and Off the first one running: Rex, then tmux, then Herdr.
  public func defaultMultiplexer() -> Multiplexer {
    if let chosen = config.multiplexer.multiplexer { return chosen }

    if let rex = try? tools.path(for: "rex"), (try? runner.run([rex, "--autostart=false", "ls", "--json"])) != nil {
      return .rex
    }
    if let tmux = try? tools.path(for: "tmux"), (try? runner.run([tmux, "list-sessions"])) != nil {
      return .tmux
    }
    if (try? tools.path(for: "herdr")) != nil { return .herdr }

    return .rex
  }

  // MARK: - Hosts and paths

  /// The same name Node's os.hostname() gives Pi, unlike ProcessInfo.hostName's DNS lookup.
  public static func systemHostname() -> String {
    var buffer = [CChar](repeating: 0, count: 256)
    guard gethostname(&buffer, buffer.count) == 0 else { return ProcessInfo.processInfo.hostName }

    return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }

  func remoteHost(for origin: String?) throws -> String? {
    guard let origin, !origin.isEmpty else { return nil }

    let normalized = origin.lowercased()
    let local = localHostname.lowercased()
    let short = { (name: String) in String(name.split(separator: ".").first ?? "") }
    if [local, short(local), "localhost", "127.0.0.1"].contains(normalized) { return nil }

    guard let target = config.remoteHosts[normalized] ?? config.remoteHosts[short(normalized)],
      target.wholeMatch(of: /^[A-Za-z0-9_.@:-]+$/) != nil
    else {
      throw LinkError.hostNotAllowed(origin)
    }

    return target
  }

  private struct EditorTarget {
    var path: String
    var isDirectory: Bool

    /// Herdr types the Neovim command into a shell and passes control bytes through, so an
    /// end of paste sequence or Ctrl-C in a path would escape it.
    init(path: String, isDirectory: Bool) throws {
      guard !path.unicodeScalars.contains(where: { $0.value < 0x20 || (0x7F...0x9F).contains($0.value) }) else {
        throw LinkError.invalidValue("Paths can't contain control characters")
      }

      self.path = path
      self.isDirectory = isDirectory
    }
  }

  /// Remote paths skip the existence check, so a trailing / is what marks a remote directory.
  private func editorTarget(_ raw: String, remote: String?) throws -> EditorTarget {
    guard remote != nil else { return try localTarget(raw) }
    guard raw.hasPrefix("/") else { throw LinkError.invalidValue("Remote links need an absolute path") }

    return try EditorTarget(path: raw, isDirectory: raw.hasSuffix("/"))
  }

  private func localTarget(_ raw: String) throws -> EditorTarget {
    let path = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
      .resolvingSymlinksInPath().path
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
      throw LinkError.invalidValue("Not a file or directory: \(path)")
    }
    if raw.hasSuffix("/") && !isDirectory.boolValue { throw LinkError.invalidValue("Not a directory: \(path)") }

    return try EditorTarget(path: path, isDirectory: isDirectory.boolValue)
  }

  private func localFile(_ raw: String) throws -> String {
    let target = try localTarget(raw)
    guard !target.isDirectory else { throw LinkError.invalidValue("Not a file: \(target.path)") }

    return target.path
  }

  // MARK: - Editors

  private func openEditor(
    _ multiplexer: Multiplexer, target: EditorTarget, line: Int?, request: LinkRequest, remote: String?
  ) throws {
    let path = target.path
    let name = tabName(path)
    let directory: String
    var nvim = ["nvim"]
    if target.isDirectory {
      directory = path
      nvim.append(".")
    } else {
      directory = (path as NSString).deletingLastPathComponent
      if let line { nvim.append("+\(line)") }
      nvim += ["--", path]
    }

    switch multiplexer {
    case .rex:
      try openInRex(nvim, name: name, directory: directory, session: request.session, remote: remote)
    case .herdr:
      try openInHerdr(nvim, name: name, directory: directory, request: request, remote: remote)
    case .tmux:
      try openInTmux(nvim, name: name, directory: directory, request: request, remote: remote)
    }
  }

  /// Rex reads a label before `--` as a flag when it starts with -, so a path named --focus=false would be one.
  private func tabName(_ path: String) -> String {
    let name = (path as NSString).lastPathComponent
    guard name.utf8.first == UInt8(ascii: "-") else { return name }

    return "_" + String(name.unicodeScalars.dropFirst())
  }

  private func openInRex(_ nvim: [String], name: String, directory: String, session: String?, remote: String?)
    throws
  {
    let rex = try tools.path(for: "rex")
    let server = remote.map { ["-S", $0] } ?? []
    guard let session = try session ?? rexSessionShownInApp(rex: rex, server: server) else {
      throw LinkError.commandFailed("Rex has no session to open the file in")
    }

    // --interactive reads ~/.zshrc too, where some hosts put nvim on PATH.
    try runner.run(
      [rex] + server + ["window", "new", "-s", session, name, "-c", directory, "--interactive", "--"] + nvim)
  }

  /// Finder opens carry no session, so use one the Rex app has open.
  private func rexSessionShownInApp(rex: String, server: [String]) throws -> String? {
    struct Clients: Decodable {
      struct Client: Decodable {
        struct Info: Decodable { var kind: String? }
        var info: Info?
        var session_ids: [String]?
      }
      var clients: [Client]
    }
    struct Sessions: Decodable {
      struct Session: Decodable { var session_id: String }
      var sessions: [Session]
    }

    let clients = try JSONDecoder().decode(
      Clients.self, from: runner.run([rex] + server + ["client", "ls", "--json"]))
    if let session = clients.clients.first(where: { $0.info?.kind == "app" })?.session_ids?.first {
      return session
    }

    let sessions = try JSONDecoder().decode(
      Sessions.self, from: runner.run([rex] + server + ["ls", "--json"]))
    return sessions.sessions.first?.session_id
  }

  private func openInHerdr(
    _ nvim: [String], name: String, directory: String, request: LinkRequest, remote: String?
  ) throws {
    var create = ["tab", "create"]
    if let workspace = request.workspace { create += ["--workspace", workspace] }
    create += ["--cwd", directory, "--label", name, "--focus"]

    let created = try runHerdr(create, socket: request.socket, remote: remote)
    let pane = try herdrPaneID(created)
    try runHerdr(["pane", "run", pane, shellJoin(nvim)], socket: request.socket, remote: remote)
  }

  @discardableResult
  private func runHerdr(_ arguments: [String], socket: String?, remote: String?) throws -> Data {
    if let remote {
      var command = (["$HOME/.local/bin/herdr"] + arguments.map(shellQuote)).joined(separator: " ")
      if let socket { command = ownedRemoteSocketTest(socket) + "HERDR_SOCKET_PATH=\(shellQuote(socket)) " + command }
      return try runner.run(["/usr/bin/ssh", remote, command])
    }

    let environment = try socket.map { ["HERDR_SOCKET_PATH": try ownedSocket($0)] } ?? [:]
    return try runner.run([try tools.path(for: "herdr")] + arguments, environment: environment)
  }

  private func herdrPaneID(_ data: Data) throws -> String {
    struct Response: Decodable {
      struct Pane: Decodable { var pane_id: String }
      struct Result: Decodable {
        var pane: Pane?
        var root_pane: Pane?
      }
      var result: Result
    }

    guard let response = try? JSONDecoder().decode(Response.self, from: data),
      let pane = response.result.pane ?? response.result.root_pane
    else {
      throw LinkError.commandFailed("Herdr did not return the new pane ID")
    }

    return pane.pane_id
  }

  private func openInTmux(
    _ nvim: [String], name: String, directory: String, request: LinkRequest, remote: String?
  ) throws {
    var create = ["new-window"]
    if let pane = request.pane {
      create += ["-a", "-t", try tmuxWindow(of: pane, socket: request.socket, remote: remote)]
    } else if let session = request.session {
      create += ["-t", "\(session):"]
    }
    // Several command words make tmux run nvim directly, without a shell. tmux expands
    // -c and -n as formats, where #(cmd) runs cmd, so ## keeps each # literal.
    create += ["-c", tmuxLiteral(directory), "-n", tmuxLiteral(name), "--"] + nvim

    try runTmux(create, socket: request.socket, remote: remote)
  }

  /// new-window goes after a window, and refuses a pane.
  private func tmuxWindow(of pane: String, socket: String?, remote: String?) throws -> String {
    let shown = try runTmux(
      ["display-message", "-p", "-t", pane, "#{window_id}"], socket: socket, remote: remote)
    let window = String(decoding: shown, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard window.wholeMatch(of: /@[0-9]+/) != nil else {
      throw LinkError.commandFailed("tmux has no pane \(pane)")
    }

    return window
  }

  @discardableResult
  private func runTmux(_ arguments: [String], socket: String?, remote: String?) throws -> Data {
    if let remote {
      let test = socket.map(ownedRemoteSocketTest) ?? ""
      let server = socket.map { ["-S", $0] } ?? []
      return try runner.run(["/usr/bin/ssh", remote, test + shellJoin(["tmux"] + server + arguments)])
    }

    let server = try socket.map { ["-S", try ownedSocket($0)] } ?? []
    return try runner.run([try tools.path(for: "tmux")] + server + arguments)
  }

  /// Works on scalars because # after a Prepend scalar is part of its Character, yet tmux still reads it.
  private func tmuxLiteral(_ value: String) -> String {
    var literal = String.UnicodeScalarView()
    for scalar in value.unicodeScalars {
      if scalar == "#" { literal.append(scalar) }
      literal.append(scalar)
    }

    return String(literal)
  }

  /// The remote side of ownedSocket, so another account there can't hand a link its socket.
  private func ownedRemoteSocketTest(_ socket: String) -> String {
    let quoted = shellQuote(socket)
    return "test -S \(quoted) -a -O \(quoted) && "
  }

  /// Only talk to sockets this user owns, since any app can send a link.
  private func ownedSocket(_ path: String) throws -> String {
    let attributes = try? FileManager.default.attributesOfItem(atPath: path)
    guard attributes?[.type] as? FileAttributeType == .typeSocket,
      (attributes?[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
    else {
      throw LinkError.invalidValue("Not a socket you own: \(path)")
    }

    return path
  }

  // MARK: - Default apps

  private func openWithDefaultApp(_ raw: String, remote: String?) throws {
    let path: String
    if let remote {
      path = try copyRemoteFile(raw, from: remote)
    } else {
      path = try localFile(raw)
    }

    try runner.run(["/usr/bin/open"] + (isDocument(path) ? [] : ["-t"]) + [path])
  }

  /// Any web page can send a link, so only documents and images open in their own app. Everything else opens
  /// as text, because Terminal runs a .command file, and a profile, installer or shortcut starts something too.
  private func isDocument(_ path: String) -> Bool {
    guard let type = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentTypeKey]).contentType,
      type.conforms(to: .content)
    else { return false }

    let launchers = [.script, .executable] + ["com.apple.mobileconfig", "com.apple.shortcut"].compactMap { UTType($0) }
    return !launchers.contains { type.conforms(to: $0) }
  }

  private func copyRemoteFile(_ path: String, from remote: String) throws -> String {
    guard path.hasPrefix("/") else { throw LinkError.invalidValue("Remote links need an absolute path") }

    let ext = (path as NSString).pathExtension
    let suffix = ext.wholeMatch(of: /^[A-Za-z0-9]{1,8}$/) != nil ? ".\(ext)" : ""
    let digest = SHA256.hash(data: Data("\(remote)\0\(path)".utf8))
    let name = digest.prefix(10).map { String(format: "%02x", $0) }.joined() + suffix

    let data = try runner.run(["/usr/bin/ssh", remote, "cat -- \(shellQuote(path))"])
    try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    let destination = cacheDirectory.appending(path: name)
    try data.write(to: destination)

    return destination.path
  }
}
