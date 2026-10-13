import Foundation

/// colour_description in an SPS VUI (ITU-T H.264 E.1.1): the code points of Table E-3..E-5.
public struct ColourDescription: Sendable, Equatable {
    public let primaries: Int
    public let transfer: Int
    public let matrix: Int

    public init(primaries: Int, transfer: Int, matrix: Int) {
        self.primaries = primaries
        self.transfer = transfer
        self.matrix = matrix
    }
}

/// The video signal type of an SPS VUI: the range, and the colour when it is described.
public struct VideoSignal: Sendable, Equatable {
    public let fullRange: Bool
    public let colour: ColourDescription?

    public init(fullRange: Bool, colour: ColourDescription?) {
        self.fullRange = fullRange
        self.colour = colour
    }

    /// docs/protocol.md §3.2: BT.709 primaries, transfer and matrix, limited (video) range.
    public var isLimitedRangeBT709: Bool {
        !fullRange && colour == ColourDescription(primaries: 1, transfer: 1, matrix: 1)
    }
}

public enum SequenceParameterSetError: Error, Equatable {
    /// Not an SPS, truncated, or using a feature this reader skips (a scaling matrix).
    case unreadable
}

/// Reads an H.264 SPS as far as the VUI's video signal type (T8.3). The Mac's encoder never writes
/// a scaling matrix, so an SPS with one is reported as unreadable rather than parsed.
public enum SequenceParameterSet {
    static let nalType: UInt8 = 7
    /// profile_idc values whose SPS carries chroma_format_idc and bit depths (7.3.2.1.1).
    private static let highProfiles: Set<Int> = [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135]

    /// The video signal of `nal` (one SPS NAL unit, no start code), or nil when its VUI says nothing about it.
    public static func videoSignal(ofNAL nal: Data) throws -> VideoSignal? {
        guard let header = nal.first, header & 0x1F == nalType else { throw SequenceParameterSetError.unreadable }
        var bits = BitReader(rbsp(nal.dropFirst()))
        let profile = try bits.bits(8)
        try bits.skip(16) // constraint flags, level_idc
        _ = try bits.ue() // seq_parameter_set_id
        if highProfiles.contains(profile) { try skipChromaAndBitDepth(&bits) }
        try skipFrameNumbersAndOrder(&bits)
        try skipGeometry(&bits)
        guard try bits.flag() else { return nil } // vui_parameters_present_flag
        return try vuiSignal(&bits)
    }

    /// The payload without emulation prevention bytes (the 03 in 00 00 03, 7.4.1).
    public static func rbsp(_ bytes: Data) -> Data {
        var out = Data()
        var zeros = 0
        for byte in bytes {
            if zeros >= 2 && byte == 0x03 {
                zeros = 0
                continue
            }
            zeros = byte == 0 ? zeros + 1 : 0
            out.append(byte)
        }
        return out
    }

    private static func skipChromaAndBitDepth(_ bits: inout BitReader) throws {
        if try bits.ue() == 3 { try bits.skip(1) } // separate_colour_plane_flag
        _ = try bits.ue() // bit_depth_luma_minus8
        _ = try bits.ue() // bit_depth_chroma_minus8
        try bits.skip(1) // qpprime_y_zero_transform_bypass_flag
        if try bits.flag() { throw SequenceParameterSetError.unreadable } // seq_scaling_matrix_present_flag
    }

    private static func skipFrameNumbersAndOrder(_ bits: inout BitReader) throws {
        _ = try bits.ue() // log2_max_frame_num_minus4
        switch try bits.ue() { // pic_order_cnt_type
        case 0:
            _ = try bits.ue() // log2_max_pic_order_cnt_lsb_minus4
        case 1:
            try bits.skip(1) // delta_pic_order_always_zero_flag
            _ = try bits.ue() // offset_for_non_ref_pic (se, same length)
            _ = try bits.ue() // offset_for_top_to_bottom_field
            for _ in 0..<(try bits.ue()) { _ = try bits.ue() } // offset_for_ref_frame[]
        default:
            break
        }
    }

    private static func skipGeometry(_ bits: inout BitReader) throws {
        _ = try bits.ue() // max_num_ref_frames
        try bits.skip(1) // gaps_in_frame_num_value_allowed_flag
        _ = try bits.ue() // pic_width_in_mbs_minus1
        _ = try bits.ue() // pic_height_in_map_units_minus1
        if !(try bits.flag()) { try bits.skip(1) } // frame_mbs_only_flag, mb_adaptive_frame_field_flag
        try bits.skip(1) // direct_8x8_inference_flag
        if try bits.flag() { for _ in 0..<4 { _ = try bits.ue() } } // frame_cropping offsets
    }

    private static func vuiSignal(_ bits: inout BitReader) throws -> VideoSignal? {
        if try bits.flag(), try bits.bits(8) == 255 { try bits.skip(32) } // aspect_ratio_idc, Extended_SAR
        if try bits.flag() { try bits.skip(1) } // overscan_appropriate_flag
        guard try bits.flag() else { return nil } // video_signal_type_present_flag
        try bits.skip(3) // video_format
        let fullRange = try bits.flag()
        guard try bits.flag() else { return VideoSignal(fullRange: fullRange, colour: nil) }
        return VideoSignal(
            fullRange: fullRange,
            colour: ColourDescription(primaries: try bits.bits(8), transfer: try bits.bits(8), matrix: try bits.bits(8)))
    }
}

/// Reads bits most significant first; running past the end is `unreadable`.
struct BitReader {
    private let bytes: [UInt8]
    private var position = 0

    init(_ data: Data) {
        bytes = Array(data)
    }

    mutating func bit() throws -> Int {
        guard position < bytes.count * 8 else { throw SequenceParameterSetError.unreadable }
        let value = Int(bytes[position / 8] >> (7 - UInt8(position % 8))) & 1
        position += 1
        return value
    }

    mutating func flag() throws -> Bool {
        try bit() == 1
    }

    mutating func bits(_ count: Int) throws -> Int {
        var value = 0
        for _ in 0..<count { value = value << 1 | (try bit()) }
        return value
    }

    mutating func skip(_ count: Int) throws {
        _ = try bits(count)
    }

    /// Exp-Golomb ue(v) (9.1); an se(v) has the same length, so skipping one reads it this way.
    mutating func ue() throws -> Int {
        var leadingZeros = 0
        while try bit() == 0 {
            leadingZeros += 1
            guard leadingZeros < 32 else { throw SequenceParameterSetError.unreadable }
        }
        return (1 << leadingZeros) - 1 + (try bits(leadingZeros))
    }
}
