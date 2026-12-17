import SwiftUI
import AppKit

/// Draw every size directly from the same original vector mark used in the window.
@main @MainActor
enum MakeIcon {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tile = RoundedRectangle(cornerRadius: 182, style: .continuous)
        let icon = ZStack {
            tile.fill(LinearGradient(colors: [Color(hex: 0x344C60), Color(hex: 0x182531), Color(hex: 0x0D151F)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(tile.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.33), Color.white.opacity(0.05)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 6))
                .frame(width: 828, height: 828)
                .shadow(color: .black.opacity(0.24), radius: 22, y: 19)
            ExchangeMark().frame(width: 724, height: 724)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 15)
        }.frame(width: 1024, height: 1024)
        for size in [16, 32, 128, 256, 512] {
            for factor in [1, 2] {
                let renderer = ImageRenderer(content: icon)
                renderer.scale = CGFloat(size * factor) / 1024
                guard let image = renderer.cgImage,
                      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
                try data.write(to: directory.appendingPathComponent(name))
            }
        }
    }
}
