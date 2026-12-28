// Renders the Morse Runner icon: a signal standing out of the noise in a receiver's passband.
// Writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift [preview.png]   (from the repository root)
import AppKit
import SwiftUI

struct AppIcon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.33), Color(red: 0.03, green: 0.15, blue: 0.17)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.3), radius: 16, y: 10)
            // The pile-up: callers either side of the one being worked.
            HStack(alignment: .bottom, spacing: 30) {
                ForEach(Array([120, 230, 170, 520, 260, 150, 200].enumerated()), id: \.offset) { index, height in
                    Capsule()
                        .fill(index == 3 ? Color(red: 1.0, green: 0.76, blue: 0.26) : Color.white.opacity(0.5))
                        .frame(width: 58, height: CGFloat(height))
                }
            }
            .frame(height: 520, alignment: .bottom)
            .offset(y: -20)
            Capsule().fill(.white.opacity(0.9)).frame(width: 610, height: 18).offset(y: 278)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor
func png(size: Int) -> Data {
    let renderer = ImageRenderer(content: AppIcon().scaleEffect(CGFloat(size) / 1024).frame(width: CGFloat(size), height: CGFloat(size)))
    renderer.scale = 1
    guard let image = renderer.cgImage else { fatalError("render failed") }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

@MainActor
func main() throws {
    let files = FileManager.default
    let iconset = files.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
    try files.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: iconset) }
    for base in [16, 32, 128, 256, 512] {
        try png(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
        try png(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
    }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    task.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { fatalError("iconutil failed") }
    if CommandLine.arguments.count > 1 { try png(size: 1024).write(to: URL(fileURLWithPath: CommandLine.arguments[1])) }
}

try MainActor.assumeIsolated { try main() }
