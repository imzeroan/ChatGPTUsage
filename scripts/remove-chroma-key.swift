#!/usr/bin/env swift

import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("Usage: remove-chroma-key.swift <input.png> <output.png>\n".utf8))
    exit(2)
}

let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])

guard
    let imageSource = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
    let sourceImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
else {
    FileHandle.standardError.write(Data("Unable to read input image.\n".utf8))
    exit(3)
}

let width = sourceImage.width
let height = sourceImage.height
let bytesPerRow = width * 4
let colorSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

guard let context = CGContext(
    data: &pixels,
    width: width,
    height: height,
    bitsPerComponent: 8,
    bytesPerRow: bytesPerRow,
    space: colorSpace,
    bitmapInfo: bitmapInfo
) else {
    FileHandle.standardError.write(Data("Unable to create bitmap context.\n".utf8))
    exit(4)
}

context.interpolationQuality = .none
context.draw(sourceImage, in: CGRect(x: 0, y: 0, width: width, height: height))

func component(at x: Int, _ y: Int, _ channel: Int) -> Double {
    Double(pixels[y * bytesPerRow + x * 4 + channel]) / 255
}

let sampleX = width / 2
let sampleY = min(10, height - 1)
let keyRed = component(at: sampleX, sampleY, 0)
let keyGreen = component(at: sampleX, sampleY, 1)
let keyBlue = component(at: sampleX, sampleY, 2)
let transparentDistance = 0.08
let opaqueDistance = 0.32

func clamped(_ value: Double) -> Double {
    min(max(value, 0), 1)
}

for y in 0..<height {
    for x in 0..<width {
        let offset = y * bytesPerRow + x * 4
        let red = Double(pixels[offset]) / 255
        let green = Double(pixels[offset + 1]) / 255
        let blue = Double(pixels[offset + 2]) / 255
        let distance = sqrt(
            pow(keyRed - red, 2)
                + pow(keyGreen - green, 2)
                + pow(keyBlue - blue, 2)
        )
        let alpha = clamped((distance - transparentDistance) / (opaqueDistance - transparentDistance))

        guard alpha > 0.001 else {
            pixels[offset] = 0
            pixels[offset + 1] = 0
            pixels[offset + 2] = 0
            pixels[offset + 3] = 0
            continue
        }

        // 去除洋红背景与前景混色后，按 premultiplied RGBA 写回，避免边缘发黑。
        let correctedRed = clamped((red - (1 - alpha) * keyRed) / alpha)
        let correctedGreen = clamped((green - (1 - alpha) * keyGreen) / alpha)
        let correctedBlue = clamped((blue - (1 - alpha) * keyBlue) / alpha)
        pixels[offset] = UInt8((correctedRed * alpha * 255).rounded())
        pixels[offset + 1] = UInt8((correctedGreen * alpha * 255).rounded())
        pixels[offset + 2] = UInt8((correctedBlue * alpha * 255).rounded())
        pixels[offset + 3] = UInt8((alpha * 255).rounded())
    }
}

let outputData = Data(pixels)
guard
    let provider = CGDataProvider(data: outputData as CFData),
    let outputImage = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
        provider: provider,
        decode: nil,
        shouldInterpolate: true,
        intent: .defaultIntent
    ),
    let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.png" as CFString, 1, nil)
else {
    FileHandle.standardError.write(Data("Unable to create output image.\n".utf8))
    exit(5)
}

CGImageDestinationAddImage(destination, outputImage, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("Unable to write output image.\n".utf8))
    exit(6)
}
