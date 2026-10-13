import CoreVideo
import Foundation

/// T8.3: the colour a captured buffer carries into the encoder. VideoToolbox writes the SPS VUI
/// from the buffer's attachments where it has them, so every buffer is tagged BT.709 (the range
/// comes from the 420v pixel format: video range).
enum PixelBufferColour {
    /// Computed: CFString is not Sendable, so it cannot be a stored static.
    static var bt709: [(key: CFString, value: CFString)] {
        [
            (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
            (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
            (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
        ]
    }

    static func tagBT709(_ buffer: CVPixelBuffer) {
        for attachment in bt709 {
            CVBufferSetAttachment(buffer, attachment.key, attachment.value, .shouldPropagate)
        }
    }
}
