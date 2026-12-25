import AppKit
import MultiplexerLinksCore

func handle(_ url: URL) throws {
  let opener = Opener(config: try Config.load())
  let multiplexer = url.isFileURL
    ? try opener.openFile(url.path)
    : try opener.handle(LinkRequest(url: url))

  // Bring Rex forward so a click from another app lands on the new tab.
  if multiplexer == .rex, let rex = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.superlogical.rex") {
    NSWorkspace.shared.openApplication(at: rex, configuration: NSWorkspace.OpenConfiguration())
  }
}

// Command-line use: MultiplexerLinks --url URL or --file PATH.
let arguments = CommandLine.arguments
if arguments.count >= 3, ["--url", "--file"].contains(arguments[1]) {
  do {
    try handle(arguments[1] == "--url" ? URL(string: arguments[2]) ?? URL(fileURLWithPath: "") : URL(fileURLWithPath: arguments[2]))
    exit(0)
  } catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private var handledLaunchRequest = false
  private var settingsWindow: NSWindow?

  func applicationDidFinishLaunching(_ notification: Notification) {
    // A link or file opens the app and arrives right after launch; only an open
    // with neither shows the settings window.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
      if !self.handledLaunchRequest { self.showSettings() }
    }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    showSettings()
    return false
  }

  func showSettings() {
    // Read the file each time, since another program may have changed it.
    let config: Config
    do {
      config = try Config.load()
    } catch {
      showError(error)
      return
    }

    settingsWindow?.close()
    let window = SettingsWindow(config: config)
    window.delegate = self
    window.center()
    settingsWindow = window

    // Show in the Dock and app switcher while the window is open.
    NSApp.setActivationPolicy(.regular)
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
  }

  private func showError(_ error: Error) {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = "Multiplexer Links couldn't open the link"
    alert.informativeText = "\(error)"
    alert.runModal()
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    handledLaunchRequest = true
    for url in urls {
      do {
        try handle(url)
      } catch {
        showError(error)
      }
    }
  }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
