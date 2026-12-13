import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics

// "Stacked alpha" (ART.md): a frame that is w wide and 2h tall. The top half is the colour, the
// bottom half is the alpha as grey (white = opaque). This turns it into one w x h picture.
//
// Core Image counts y from the BOTTOM, so the picture's top half is y in [h, 2h).
enum StackedAlpha {
    // One shared context (no colour conversion: values pass straight through).
    static let context = CIContext(options: [
        .workingColorSpace: NSNull(),
        .outputColorSpace: NSNull(),
    ])

    // The w x h result: RGB from the top half, alpha from the bottom half's brightness.
    // The result's extent starts at (0, 0). Nothing is drawn yet (lazy).
    static func composite(_ stacked: CIImage) -> CIImage {
        let e = stacked.extent
        let h = (e.height / 2).rounded(.down)
        let size = CGRect(x: 0, y: 0, width: e.width, height: h)

        // Top half of the picture = upper half in Core Image coordinates.
        let colour = stacked
            .cropped(to: CGRect(x: e.minX, y: e.minY + h, width: e.width, height: h))
            .transformed(by: CGAffineTransform(translationX: -e.minX, y: -(e.minY + h)))
        // Bottom half of the picture = lower half in Core Image coordinates.
        let grey = stacked
            .cropped(to: CGRect(x: e.minX, y: e.minY, width: e.width, height: h))
            .transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))

        // Move the grey brightness into the alpha channel (and zero the colour).
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = grey
        matrix.rVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        matrix.aVector = CIVector(x: 0.299, y: 0.587, z: 0.114, w: 0)
        matrix.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let mask = matrix.outputImage ?? grey

        let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: size)
        let blend = CIFilter.blendWithAlphaMask()
        blend.inputImage = colour
        blend.backgroundImage = clear
        blend.maskImage = mask
        return (blend.outputImage ?? colour).cropped(to: size)
    }

    // Convenience for tests: a stacked w x 2h picture in, a w x h picture with alpha out.
    // The result is premultiplied RGBA, 8 bits per channel.
    static func apply(to image: CGImage) -> CGImage? {
        let out = composite(CIImage(cgImage: image))
        return context.createCGImage(out, from: out.extent, format: .RGBA8,
                                     colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }
}
