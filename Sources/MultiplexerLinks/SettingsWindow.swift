import AppKit
import MultiplexerLinksCore

/// The window shown when you open the app itself: where links open, and which
/// remote hosts links may come from. Built in AppKit because Command Line Tools
/// ship without SwiftUI's macro plugins.
final class SettingsWindow: NSWindow {
  private var config: Config
  private let picker = NSSegmentedControl(
    labels: LinkSetting.allCases.map(\.label), trackingMode: .selectOne, target: nil, action: nil)
  private let detail = SettingsWindow.wrappingLabel(size: NSFont.smallSystemFontSize, color: .secondaryLabelColor)
  private let hostRows = NSStackView()
  private let originField = NSTextField()
  private let targetField = NSTextField()
  private let problem = SettingsWindow.wrappingLabel(size: NSFont.smallSystemFontSize, color: .systemRed)

  init(config: Config) {
    self.config = config
    super.init(contentRect: NSRect(x: 0, y: 0, width: 520, height: 10), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    title = "Multiplexer Links"
    isReleasedWhenClosed = false

    picker.target = self
    picker.action = #selector(pickMultiplexer)
    picker.segmentDistribution = .fillEqually
    picker.selectedSegment = LinkSetting.allCases.firstIndex(of: config.multiplexer) ?? 0

    hostRows.orientation = .vertical
    hostRows.alignment = .leading
    hostRows.spacing = 6

    originField.placeholderString = "Hostname in links"
    targetField.placeholderString = "SSH or Rex host"
    let add = NSButton(title: "Add", target: self, action: #selector(addHost))
    targetField.target = self
    targetField.action = #selector(addHost)
    let addRow = NSStackView(views: [originField, targetField, add])
    addRow.distribution = .fill
    originField.widthAnchor.constraint(equalTo: targetField.widthAnchor).isActive = true

    problem.isHidden = true

    let content = NSStackView(views: [
      Self.heading("Open links in"), picker, detail,
      Self.wrappingLabel(
        "Programs that write these links can read this setting, from ~/.config/multiplexer-links/config.json.",
        size: NSFont.smallSystemFontSize, color: .tertiaryLabelColor),
      Self.separator(),
      Self.heading("Remote hosts"),
      Self.wrappingLabel(
        "Links written on these machines open there, through rex -S or SSH. Links from other machines are refused.",
        size: NSFont.smallSystemFontSize, color: .secondaryLabelColor),
      hostRows, addRow, problem,
    ])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 10
    content.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
    content.setCustomSpacing(18, after: content.views[3])
    content.setCustomSpacing(18, after: content.views[4])
    for view in content.views {
      view.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -40).isActive = true
    }
    content.widthAnchor.constraint(equalToConstant: 520).isActive = true

    contentView = content
    refresh()
  }

  private func refresh() {
    detail.stringValue = config.multiplexer.detail

    hostRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
    if config.remoteHosts.isEmpty {
      hostRows.addArrangedSubview(Self.wrappingLabel("No remote hosts.", size: NSFont.systemFontSize, color: .tertiaryLabelColor))
    }
    for origin in config.remoteHosts.keys.sorted() {
      let name = NSTextField(labelWithString: origin)
      let target = NSTextField(labelWithString: "→ \(config.remoteHosts[origin] ?? "")")
      target.textColor = .secondaryLabelColor
      let remove = NSButton(
        image: NSImage(systemSymbolName: "minus.circle", accessibilityDescription: "Remove \(origin)")!,
        target: self, action: #selector(removeHost(_:)))
      remove.isBordered = false
      remove.identifier = NSUserInterfaceItemIdentifier(origin)
      remove.toolTip = "Remove \(origin)"
      let spacer = NSView()
      spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
      let row = NSStackView(views: [name, target, spacer, remove])
      hostRows.addArrangedSubview(row)
      row.widthAnchor.constraint(equalTo: hostRows.widthAnchor).isActive = true
    }
  }

  private func save() {
    do {
      try config.save()
      problem.isHidden = true
    } catch {
      show("Couldn't save \(Config.defaultURL.path): \(error)")
    }
    refresh()
  }

  private func show(_ message: String) {
    problem.stringValue = message
    problem.isHidden = false
  }

  @objc private func pickMultiplexer() {
    config.multiplexer = LinkSetting.allCases[picker.selectedSegment]
    save()
  }

  @objc private func addHost() {
    let origin = originField.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
    let target = targetField.stringValue.trimmingCharacters(in: .whitespaces)
    guard !origin.isEmpty, !target.isEmpty else { return }
    guard target.wholeMatch(of: /[A-Za-z0-9_.@:-]+/) != nil else {
      show("A host can only use letters, digits and . _ @ : -")
      return
    }

    config.remoteHosts[origin] = target
    originField.stringValue = ""
    targetField.stringValue = ""
    save()
  }

  @objc private func removeHost(_ sender: NSButton) {
    guard let origin = sender.identifier?.rawValue else { return }

    config.remoteHosts[origin] = nil
    save()
  }

  private static func heading(_ text: String) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    return label
  }

  private static func wrappingLabel(_ text: String = "", size: CGFloat, color: NSColor) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = .systemFont(ofSize: size)
    label.textColor = color
    return label
  }

  private static func separator() -> NSBox {
    let box = NSBox()
    box.boxType = .separator
    return box
  }
}
