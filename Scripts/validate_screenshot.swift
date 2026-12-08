#!/usr/bin/env swift
import AppKit
import Foundation

// Reject blank/near-uniform captures without external packages. Pixel diversity
// alone cannot prove destination; XCUITest independently verifies UI identity.
let urls = CommandLine.arguments.dropFirst()
guard !urls.isEmpty else { exit(2) }
var failures = 0
for path in urls {
    guard let image = NSImage(contentsOfFile: path),
          let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          bitmap.pixelsWide >= 300, bitmap.pixelsHigh >= 600 else {
        print("Invalid capture: \(path)")
        failures += 1
        continue
    }
    var buckets: Set<Int> = []
    for y in stride(from: bitmap.pixelsHigh / 10, to: bitmap.pixelsHigh * 9 / 10, by: max(1, bitmap.pixelsHigh / 64)) {
        for x in stride(from: 0, to: bitmap.pixelsWide, by: max(1, bitmap.pixelsWide / 64)) {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            let r = Int(color.redComponent * 15)
            let g = Int(color.greenComponent * 15)
            let b = Int(color.blueComponent * 15)
            buckets.insert(r * 256 + g * 16 + b)
        }
    }
    if buckets.count < 8 {
        print("Blank or near-uniform capture: \(path), colors: \(buckets.count)")
        failures += 1
    }
}
exit(failures == 0 ? 0 : 1)
