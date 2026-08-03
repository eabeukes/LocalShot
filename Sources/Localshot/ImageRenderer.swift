import AppKit

enum ImageRenderer {
    static func render(
        capture: CGImage,
        screenSize: CGSize,
        selection: CGRect,
        annotations: [Annotation],
        downscaleRetina: Bool
    ) -> NSImage? {
        let sourceScale = CGFloat(capture.width) / screenSize.width
        let outputScale = downscaleRetina ? 1 : sourceScale
        let pixelWidth = max(1, Int((selection.width * outputScale).rounded()))
        let pixelHeight = max(1, Int((selection.height * outputScale).rounded()))

        let colorSpace = capture.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let bitmapContext = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let sourceRect = CGRect(
            x: selection.minX * sourceScale,
            y: selection.minY * sourceScale,
            width: selection.width * sourceScale,
            height: selection.height * sourceScale
        ).integral
        guard let croppedCapture = capture.cropping(to: sourceRect) else { return nil }

        bitmapContext.interpolationQuality = .high
        bitmapContext.draw(
            croppedCapture,
            in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight)
        )

        let context = NSGraphicsContext(cgContext: bitmapContext, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        bitmapContext.saveGState()
        bitmapContext.translateBy(x: 0, y: CGFloat(pixelHeight))
        bitmapContext.scaleBy(x: outputScale, y: -outputScale)
        bitmapContext.translateBy(x: -selection.minX, y: -selection.minY)
        for annotation in annotations {
            annotation.draw()
        }
        bitmapContext.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        guard let output = bitmapContext.makeImage() else { return nil }
        return NSImage(cgImage: output, size: selection.size)
    }

    static func pngData(from image: NSImage) -> Data? {
        // Round-tripping through `tiffRepresentation` materialises a full
        // uncompressed copy of the image and then a second copy in the
        // NSBitmapImageRep, so a 5K selection is held three times over at
        // once. `render(...)` already produced a CGImage-backed NSImage, so
        // encode straight from that backing.
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            bitmap.size = image.size
            if let data = bitmap.representation(using: .png, properties: [:]) {
                return data
            }
        }

        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}
