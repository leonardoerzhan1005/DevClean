#!/usr/bin/env swift
// Draws the app icon and assembles AppIcon.icns.
import AppKit
import Foundation

let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "./build"
let iconset = URL(fileURLWithPath: outputDir).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

/// The icon is the 3D DevClean logo (Assets/logo-3d.png) on a dark
/// tile in the macOS grid: 824 of 1024, corner radius 185.
let logo = NSImage(contentsOfFile: "Assets/logo-3d.png")

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let k = size / 1024
    let tile = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    let path = NSBezierPath(roundedRect: tile, xRadius: 185 * k, yRadius: 185 * k)
    NSGradient(colors: [NSColor(red: 0.12, green: 0.13, blue: 0.17, alpha: 1),
                        NSColor(red: 0.05, green: 0.055, blue: 0.07, alpha: 1)])!
        .draw(in: path, angle: -90)
    NSColor.white.withAlphaComponent(0.08).setStroke()
    path.lineWidth = max(1, 3 * k)
    path.stroke()
    if let logo {
        let side = 660 * k
        logo.draw(in: NSRect(x: (size - side) / 2, y: (size - side) / 2 - 6 * k, width: side, height: side),
                  from: .zero, operation: .sourceOver, fraction: 1)
    }
    image.unlockFocus()
    return image
}

let variants: [(String, CGFloat)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024)
]

for (name, size) in variants {
    let image = drawIcon(size: size)
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { continue }
    try? png.write(to: iconset.appendingPathComponent("\(name).png"))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path,
                  "-o", URL(fileURLWithPath: outputDir).appendingPathComponent("AppIcon.icns").path]
try? task.run()
task.waitUntilExit()
print("icon: \(task.terminationStatus == 0 ? "ok" : "failed")")
