import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 4 else {
    fputs("usage: make-icon <source.png> <output.png> <output.icns>\n", stderr)
    exit(2)
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let icnsURL = URL(fileURLWithPath: CommandLine.arguments[3])
guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fputs("Unable to read source icon\n", stderr)
    exit(1)
}

let size = 1024
let bytesPerRow = size * 4
var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(
    data: &pixels,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: bytesPerRow,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Unable to create icon canvas\n", stderr)
    exit(1)
}

context.interpolationQuality = .high
context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))

func isBackground(_ pixel: Int) -> Bool {
    let offset = pixel * 4
    let red = Int(pixels[offset])
    let green = Int(pixels[offset + 1])
    let blue = Int(pixels[offset + 2])
    return min(red, green, blue) >= 218 && max(red, green, blue) - min(red, green, blue) <= 22
}

var visited = [Bool](repeating: false, count: size * size)
var queue: [Int] = []
queue.reserveCapacity(size * 8)

func enqueue(_ pixel: Int) {
    guard !visited[pixel], isBackground(pixel) else { return }
    visited[pixel] = true
    queue.append(pixel)
}

for coordinate in 0..<size {
    enqueue(coordinate)
    enqueue((size - 1) * size + coordinate)
    enqueue(coordinate * size)
    enqueue(coordinate * size + size - 1)
}

var cursor = 0
while cursor < queue.count {
    let pixel = queue[cursor]
    cursor += 1
    let x = pixel % size
    let y = pixel / size
    if x > 0 { enqueue(pixel - 1) }
    if x + 1 < size { enqueue(pixel + 1) }
    if y > 0 { enqueue(pixel - size) }
    if y + 1 < size { enqueue(pixel + size) }
}

for pixel in queue {
    let offset = pixel * 4
    pixels[offset] = 0
    pixels[offset + 1] = 0
    pixels[offset + 2] = 0
    pixels[offset + 3] = 0
}

guard let result = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
          outputURL as CFURL,
          UTType.png.identifier as CFString,
          1,
          nil
      ) else {
    fputs("Unable to create output icon\n", stderr)
    exit(1)
}
CGImageDestinationAddImage(destination, result, nil)
guard CGImageDestinationFinalize(destination) else {
    fputs("Unable to write output icon\n", stderr)
    exit(1)
}

func resized(_ image: CGImage, to size: Int) -> CGImage? {
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return context.makeImage()
}

func pngData(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
}

func bigEndianBytes(_ value: Int) -> [UInt8] {
    let number = UInt32(value)
    return [
        UInt8((number >> 24) & 0xff),
        UInt8((number >> 16) & 0xff),
        UInt8((number >> 8) & 0xff),
        UInt8(number & 0xff)
    ]
}

let representations: [(type: String, size: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("icp6", 64),
    ("ic12", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic13", 256),
    ("ic09", 512),
    ("ic14", 512),
    ("ic10", 1024)
]

var chunks = Data()
for representation in representations {
    guard let resizedImage = resized(result, to: representation.size),
          let data = pngData(resizedImage) else {
        fputs("Unable to create \(representation.size)px icon representation\n", stderr)
        exit(1)
    }
    chunks.append(contentsOf: representation.type.utf8)
    chunks.append(contentsOf: bigEndianBytes(data.count + 8))
    chunks.append(data)
}

var icns = Data("icns".utf8)
icns.append(contentsOf: bigEndianBytes(chunks.count + 8))
icns.append(chunks)
do {
    try icns.write(to: icnsURL, options: .atomic)
} catch {
    fputs("Unable to write ICNS: \(error.localizedDescription)\n", stderr)
    exit(1)
}
