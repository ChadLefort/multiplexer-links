import Foundation

@testable import MultiplexerLinksCore

// Command Line Tools ship without the Swift Testing macros or XCTest, so these
// checks run as a plain executable: swift run MultiplexerLinksChecks.
nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var currentCheck = ""

func expect(_ condition: Bool, _ message: @autoclosure () -> String = "", line: Int = #line) {
  if !condition {
    failures += 1
    print("FAIL \(currentCheck) (line \(line)) \(message())")
  }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, line: Int = #line) {
  expect(actual == expected, "\n  got:      \(actual)\n  expected: \(expected)", line: line)
}

func expectThrows(line: Int = #line, _ body: () throws -> Void) {
  do {
    try body()
    expect(false, "expected an error", line: line)
  } catch {}
}

func check(_ name: String, _ body: () throws -> Void) {
  currentCheck = name
  do { try body() } catch {
    failures += 1
    print("FAIL \(name): \(error)")
  }
}

final class RecordingRunner: CommandRunner {
  var calls: [[String]] = []
  var environments: [[String: String]] = []
  var outputs: [String: String] = [:]

  func run(_ argv: [String], environment: [String: String]) throws -> Data {
    calls.append(argv)
    environments.append(environment)
    if argv.contains(where: { $0.contains("display-message") }) { return Data("@7\n".utf8) }

    let key = argv.dropFirst().prefix(2).joined(separator: " ")
    return Data((outputs[key] ?? "").utf8)
  }
}

struct Fixture {
  let runner = RecordingRunner()
  let directory: URL
  let file: URL

  init(name: String = "demo file.ts") throws {
    let created = FileManager.default.temporaryDirectory.appending(path: "multiplexer-links-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: created, withIntermediateDirectories: true)
    directory = created.resolvingSymlinksInPath()
    file = directory.appending(path: name)
    try Data("export {};".utf8).write(to: file)
  }

  func opener(_ config: Config = Config(remoteHosts: ["build-server": "devbox"])) -> Opener {
    Opener(
      config: config,
      runner: runner,
      tools: ToolLocator(overrides: ["rex": "/bin/rex", "herdr": "/bin/herdr", "tmux": "/bin/tmux"]),
      localHostname: "laptop",
      cacheDirectory: directory.appending(path: "cache")
    )
  }

  func directory(_ name: String) throws -> URL {
    let directory = directory.appending(path: name)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  func url(_ action: String, _ items: [String: String]) -> URL {
    var components = URLComponents()
    components.scheme = "multiplexer-links"
    components.host = action
    components.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    return components.url!
  }
}

check("opensNeovimInTheLinkedRexSession") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", ["mux": "rex", "path": fixture.file.path, "line": "42", "session": "session:abc-1"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls, [[
    "/bin/rex", "window", "new", "-s", "session:abc-1", "demo file.ts", "-c", fixture.directory.path,
    "--interactive", "--", "nvim", "+42", "--", fixture.file.path,
  ]])
}

check("routesRemoteRexLinksThroughTheRexHost") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", [
    "mux": "rex", "path": "/home/me/app/useConfig.ts", "host": "build-server", "session": "session:remote",
  ])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls, [[
    "/bin/rex", "-S", "devbox", "window", "new", "-s", "session:remote", "useConfig.ts", "-c", "/home/me/app",
    "--interactive", "--", "nvim", "--", "/home/me/app/useConfig.ts",
  ]])
}

check("opensFinderFilesInTheSessionTheRexAppShows") {
  let fixture = try Fixture()
  fixture.runner.outputs["client ls"] = """
    {"clients":[{"info":{"kind":"cli"}},{"info":{"kind":"app"},"session_ids":["session:shown"]}]}
    """

  try fixture.opener().openFile(fixture.file.path)

  expectEqual(fixture.runner.calls.last, [
    "/bin/rex", "window", "new", "-s", "session:shown", "demo file.ts", "-c", fixture.directory.path,
    "--interactive", "--", "nvim", "--", fixture.file.path,
  ])
}

check("opensHerdrTabsThenRunsNeovimInTheNewPane") {
  let fixture = try Fixture()
  fixture.runner.outputs["tab create"] = #"{"result":{"root_pane":{"pane_id":"w1:p10"}}}"#
  let url = fixture.url("nvim", ["mux": "herdr", "path": fixture.file.path, "line": "7", "workspace": "w1"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls, [
    ["/bin/herdr", "tab", "create", "--workspace", "w1", "--cwd", fixture.directory.path, "--label", "demo file.ts", "--focus"],
    ["/bin/herdr", "pane", "run", "w1:p10", "nvim +7 -- '\(fixture.file.path)'"],
  ])
}

check("routesRemoteHerdrLinksOverSSH") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", ["mux": "herdr", "path": "/home/me/a.ts", "host": "build-server", "workspace": "wC"])

  // The stub returns no pane ID, so the second step fails after the SSH call.
  expectThrows { try fixture.opener().handle(LinkRequest(url: url)) }
  expectEqual(fixture.runner.calls, [[
    "/usr/bin/ssh", "devbox",
    "$HOME/.local/bin/herdr tab create --workspace wC --cwd /home/me --label a.ts --focus",
  ]])
}

check("opensTmuxWindowsBesideTheLinkedPane") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", ["mux": "tmux", "path": fixture.file.path, "pane": "%3"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.last, [
    "/bin/tmux", "new-window", "-a", "-t", "@7", "-c", fixture.directory.path, "-n", "demo file.ts",
    "--", "nvim", "--", fixture.file.path,
  ])
}

check("opensAWindowInARealTmux") {
  guard let tmux = try? ToolLocator().path(for: "tmux") else { return print("Skipped the real tmux: it isn't installed") }

  let fixture = try Fixture()
  // macOS keeps a socket's path under 104 characters, which its temporary folder nearly fills.
  let socket = "/tmp/multiplexer-links-\(ProcessInfo.processInfo.processIdentifier).sock"
  let run = { (arguments: [String]) in
    String(decoding: try ProcessRunner().run([tmux, "-f", "/dev/null", "-S", socket] + arguments), as: UTF8.self)
      .split(separator: "\n").map(String.init)
  }
  defer {
    _ = try? run(["kill-server"])
    try? FileManager.default.removeItem(atPath: socket)
  }

  let pane = try run(["new-session", "-d", "-s", "work", "-P", "-F", "#{pane_id}", "/bin/sh"])[0]
  // Keeps the new window when Neovim isn't installed.
  _ = try run(["set-option", "-g", "remain-on-exit", "on"])
  let url = fixture.url("nvim", ["mux": "tmux", "path": fixture.file.path, "pane": pane, "socket": socket])
  try Opener(config: Config(), localHostname: "laptop").handle(LinkRequest(url: url))

  expectEqual(try run(["list-windows", "-F", "#{window_index} #{window_name}"]).last, "1 demo file.ts")
}

check("keepsOptionShapedFileNamesFromBecomingFlags") {
  let fixture = try Fixture(name: "--focus=false")
  let url = fixture.url("nvim", ["mux": "rex", "path": fixture.file.path, "session": "session:abc-1"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls, [[
    "/bin/rex", "window", "new", "-s", "session:abc-1", "_-focus=false", "-c", fixture.directory.path,
    "--interactive", "--", "nvim", "--", fixture.file.path,
  ]])
}

check("keepsTmuxFromRunningCommandsInPaths") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", [
    "mux": "tmux", "path": "/home/me/#(touch pwned)/#{pane_id}.ts", "host": "build-server", "pane": "%3",
  ])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.last, [
    "/usr/bin/ssh", "devbox",
    "tmux new-window -a -t @7 -c '/home/me/##(touch pwned)' -n '##{pane_id}.ts' -- nvim -- '/home/me/#(touch pwned)/#{pane_id}.ts'",
  ])
}

check("opensLocalDirectoriesInNeovimFromThatDirectory") {
  let fixture = try Fixture()
  let directory = try fixture.directory("web app")
  let url = fixture.url("nvim", ["mux": "rex", "path": directory.path, "line": "42", "session": "session:abc-1"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls, [[
    "/bin/rex", "window", "new", "-s", "session:abc-1", "web app", "-c", directory.path,
    "--interactive", "--", "nvim", ".",
  ]])
}

check("readsATrailingSlashAsARemoteDirectory") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", [
    "mux": "rex", "path": "/srv/project/", "line": "9", "host": "build-server", "session": "session:remote",
  ])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls, [[
    "/bin/rex", "-S", "devbox", "window", "new", "-s", "session:remote", "project", "-c", "/srv/project/",
    "--interactive", "--", "nvim", ".",
  ]])
}

check("refusesATrailingSlashOnALocalFile") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", ["mux": "rex", "path": fixture.file.path + "/", "session": "session:abc-1"])

  expectThrows { try fixture.opener().handle(LinkRequest(url: url)) }
  expect(fixture.runner.calls.isEmpty)
}

check("keepsOptionShapedDirectoryNamesFromBecomingFlags") {
  let fixture = try Fixture()
  let directory = try fixture.directory("--focus=false")
  let url = fixture.url("nvim", ["mux": "rex", "path": directory.path + "/", "session": "session:abc-1"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls, [[
    "/bin/rex", "window", "new", "-s", "session:abc-1", "_-focus=false", "-c", directory.path,
    "--interactive", "--", "nvim", ".",
  ]])
}

check("keepsTmuxFromRunningCommandsInDirectoryPaths") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", [
    "mux": "tmux", "path": "/srv/#(touch pwned)/", "host": "build-server", "pane": "%3",
  ])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.last, [
    "/usr/bin/ssh", "devbox",
    "tmux new-window -a -t @7 -c '/srv/##(touch pwned)/' -n '##(touch pwned)' -- nvim .",
  ])
}

check("quotesShellWordsByteByByte") {
  let words = [
    "it'\u{301}; echo injected", "\u{0D4E};echo>/dev/null", #"a\b'c"#, "", "/srv/plain-file_1.ts",
    "$HOME `echo injected` \"q\" *",
  ]
  expectEqual(shellQuote("\u{0D4E};x"), "'\u{0D4E};x'")
  for shell in ["/bin/sh", "/bin/bash", "/bin/zsh"] {
    for word in words {
      let output = try ProcessRunner().run([shell, "-c", "printf %s \(shellQuote(word))"])
      expectEqual(String(decoding: output, as: UTF8.self), word)
    }
  }
  // fish reads \\ and \' as escapes inside single quotes, so both stay outside them.
  expectEqual(shellQuote(#"a\b'c"#), #"'a'\\'b'\''c'"#)
}

check("quotesRemoteFileCopiesWithCombiningMarks") {
  let fixture = try Fixture()
  let url = fixture.url("image", ["path": "/srv/it'\u{301}s.png", "host": "build-server"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.first, ["/usr/bin/ssh", "devbox", "cat -- '/srv/it'\\''\u{301}s.png'"])
}

check("quotesTheNeovimCommandHerdrTypes") {
  let fixture = try Fixture(name: "\u{0D4E};injected.ts")
  fixture.runner.outputs["tab create"] = #"{"result":{"root_pane":{"pane_id":"w1:p10"}}}"#
  let url = fixture.url("nvim", ["mux": "herdr", "path": fixture.file.path, "workspace": "w1"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.last, ["/bin/herdr", "pane", "run", "w1:p10", "nvim -- '\(fixture.file.path)'"])
}

check("keepsTmuxFromRunningCommandsAfterPrependMarks") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", [
    "mux": "tmux", "path": "/srv/\u{0600}#(echo injected)/", "host": "build-server", "pane": "%3",
  ])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.last, [
    "/usr/bin/ssh", "devbox",
    "tmux new-window -a -t @7 -c '/srv/\u{0600}##(echo injected)/' -n '\u{0600}##(echo injected)' -- nvim .",
  ])
}

check("refusesControlCharactersInEditorPaths") {
  for control in ["\u{1b}[201~", "\u{3}", "\u{7f}", "\u{85}"] {
    for mux in Multiplexer.allCases {
      let fixture = try Fixture()
      let url = fixture.url("nvim", [
        "mux": mux.rawValue, "path": "/srv/a\(control)b.ts", "host": "build-server", "session": "session:remote",
        "workspace": "w1", "pane": "%3",
      ])

      expectThrows { try fixture.opener().handle(LinkRequest(url: url)) }
      expect(fixture.runner.calls.isEmpty, "\(mux) ran \(fixture.runner.calls)")
    }
  }

  let fixture = try Fixture(name: "a\u{1b}[201~b.ts")
  expectThrows { try fixture.opener(Config(multiplexer: .herdr)).openFile(fixture.file.path) }
  expect(fixture.runner.calls.isEmpty)
}

check("checksRemoteSocketsBelongToTheUser") {
  let fixture = try Fixture()
  let socket = "/tmp/tmux-1000/my sock"
  let url = fixture.url("nvim", [
    "mux": "tmux", "path": "/srv/a.ts", "host": "build-server", "pane": "%3", "socket": socket,
  ])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.last, [
    "/usr/bin/ssh", "devbox",
    "test -S '\(socket)' -a -O '\(socket)' && tmux -S '\(socket)' new-window -a -t @7 -c /srv -n a.ts -- nvim -- /srv/a.ts",
  ])
}

check("checksRemoteHerdrSocketsBelongToTheUser") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", [
    "mux": "herdr", "path": "/home/me/a.ts", "host": "build-server", "workspace": "wC", "socket": "/run/herdr.sock",
  ])

  expectThrows { try fixture.opener().handle(LinkRequest(url: url)) }
  expectEqual(fixture.runner.calls, [[
    "/usr/bin/ssh", "devbox",
    "test -S /run/herdr.sock -a -O /run/herdr.sock && HERDR_SOCKET_PATH=/run/herdr.sock $HOME/.local/bin/herdr tab create --workspace wC --cwd /home/me --label a.ts --focus",
  ]])
}

check("keepsDashesWithCombiningMarksFromBecomingFlags") {
  let fixture = try Fixture(name: "-\u{301}focus=false")
  let url = fixture.url("nvim", ["mux": "rex", "path": fixture.file.path, "session": "session:abc-1"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.first?[5], "_\u{301}focus=false")
}

check("usesTheConfiguredDefaultWithoutMux") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", ["path": fixture.file.path])

  try fixture.opener(Config(multiplexer: .tmux)).handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.first?.first, "/bin/tmux")
}

check("rejectsUnknownHosts") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", ["path": "/etc/hosts", "host": "stranger"])

  do {
    try fixture.opener().handle(LinkRequest(url: url))
    expect(false, "expected hostNotAllowed")
  } catch {
    expectEqual(error as? LinkError, .hostNotAllowed("stranger"))
  }
  expect(fixture.runner.calls.isEmpty)
}

check("rejectsUnsafeTargets") {
  let cases: [[String: String]] = [
    ["session": "a b"], ["pane": "3"], ["socket": "relative.sock"], ["workspace": "w1;rm"], ["mux": "screen"],
  ]
  for items in cases {
    let fixture = try Fixture()
    let url = fixture.url("nvim", items.merging(["path": fixture.file.path]) { $1 })

    expectThrows { _ = try LinkRequest(url: url) }
  }
}

check("refusesSocketsTheUserDoesNotOwn") {
  let fixture = try Fixture()
  let url = fixture.url("nvim", ["mux": "tmux", "path": fixture.file.path, "socket": fixture.file.path])

  expectThrows { try fixture.opener().handle(LinkRequest(url: url)) }
  expect(fixture.runner.calls.isEmpty)
}

check("opensLocalFilesWithTheDefaultApp") {
  let fixture = try Fixture(name: "read me; $(x).md")

  try fixture.opener().handle(LinkRequest(url: fixture.url("open", ["path": fixture.file.path])))

  expectEqual(fixture.runner.calls, [["/usr/bin/open", fixture.file.path]])
}

check("opensWhatMacOSWouldRunAsText") {
  for name in ["go.command", "go.sh", "go.py", "go.terminal", "go.mobileconfig", "go.fileloc", "go.pkg", "go"] {
    let fixture = try Fixture(name: name)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.file.path)

    try fixture.opener().handle(LinkRequest(url: fixture.url("open", ["path": fixture.file.path])))

    expectEqual(fixture.runner.calls, [["/usr/bin/open", "-t", fixture.file.path]])
  }
}

check("copiesRemoteFilesBeforeOpeningThem") {
  let fixture = try Fixture()
  let url = fixture.url("image", ["path": "/tmp/remote image.png", "host": "build-server"])

  try fixture.opener().handle(LinkRequest(url: url))

  expectEqual(fixture.runner.calls.first, ["/usr/bin/ssh", "devbox", "cat -- '/tmp/remote image.png'"])
  let opened = fixture.runner.calls.last?.last ?? ""
  expect(opened.hasPrefix(fixture.directory.appending(path: "cache").path))
  expect(opened.hasSuffix(".png"))
}

check("rejectsMissingLocalFiles") {
  let fixture = try Fixture()
  let url = fixture.url("open", ["path": fixture.directory.appending(path: "missing.md").path])

  expectThrows { try fixture.opener().handle(LinkRequest(url: url)) }
}

check("autoPrefersARunningRex") {
  let fixture = try Fixture()
  fixture.runner.outputs["client ls"] = #"{"clients":[{"info":{"kind":"app"},"session_ids":["session:shown"]}]}"#

  try fixture.opener(Config(multiplexer: .auto)).openFile(fixture.file.path)

  expectEqual(fixture.runner.calls.first, ["/bin/rex", "--autostart=false", "ls", "--json"])
  expectEqual(fixture.runner.calls.last?.first, "/bin/rex")
}

check("savesConfigAndKeepsOtherKeys") {
  let fixture = try Fixture()
  let url = fixture.directory.appending(path: "config.json")
  try Data(#"{"note": "kept", "multiplexer": "rex"}"#.utf8).write(to: url)

  try Config(multiplexer: .tmux, remoteHosts: ["Devbox": "devbox"]).save(to: url)

  expectEqual(try Config.load(from: url), Config(multiplexer: .tmux, remoteHosts: ["devbox": "devbox"]))
  let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
  expectEqual(object?["note"] as? String, "kept")
}

check("rejectsUnknownSettings") {
  let fixture = try Fixture()
  let url = fixture.directory.appending(path: "config.json")
  try Data(#"{"multiplexer": "screen"}"#.utf8).write(to: url)

  expectThrows { _ = try Config.load(from: url) }
}

print(failures == 0 ? "All checks passed" : "\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
