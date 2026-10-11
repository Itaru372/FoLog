import Foundation

// The approved Close Circle artwork is the icon source of truth.
// Usage: swift scripts/render_icon.swift <destination.png>
guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: swift scripts/render_icon.swift <destination.png>")
}
let script = URL(fileURLWithPath: #filePath)
let root = script.deletingLastPathComponent().deletingLastPathComponent()
let artwork = root.appendingPathComponent("docs/design-exploration/2026-10-10/app-icon-final.png")
let data = try Data(contentsOf: artwork)
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
