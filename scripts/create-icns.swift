import AppKit
import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: create-icns.swift <input.iconset> <output.icns>\n", stderr)
    exit(64)
}

let inputDirectoryURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let imageNames = [
    "icon_16x16.png",
    "icon_16x16@2x.png",
    "icon_32x32@2x.png",
    "icon_128x128.png",
    "icon_128x128@2x.png",
    "icon_256x256@2x.png",
    "icon_512x512@2x.png",
]

var images: [CGImage] = []
for imageName in imageNames {
    let imageURL = inputDirectoryURL.appendingPathComponent(imageName)
    guard
        let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        fputs("Unable to read \(imageURL.path).\n", stderr)
        exit(65)
    }
    images.append(image)
}

guard let destination = CGImageDestinationCreateWithURL(
    outputURL as CFURL,
    "com.apple.icns" as CFString,
    images.count,
    nil
) else {
    fputs("Unable to create ICNS destination.\n", stderr)
    exit(73)
}

for image in images {
    CGImageDestinationAddImage(destination, image, nil)
}

guard CGImageDestinationFinalize(destination) else {
    fputs("Unable to finalize ICNS file.\n", stderr)
    exit(74)
}
