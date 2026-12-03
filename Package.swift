// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "MultiplexerLinks",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "MultiplexerLinks", targets: ["MultiplexerLinks"])
  ],
  targets: [
    .target(name: "MultiplexerLinksCore"),
    .executableTarget(name: "MultiplexerLinks", dependencies: ["MultiplexerLinksCore"]),
    .executableTarget(name: "MultiplexerLinksChecks", dependencies: ["MultiplexerLinksCore"]),
  ]
)
