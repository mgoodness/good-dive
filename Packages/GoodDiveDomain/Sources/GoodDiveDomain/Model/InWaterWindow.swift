import Foundation

/// The portion of a Dive's samples deeper than the 0.75 m surface threshold,
/// over which duration, average depth, temperature and SCR are computed
/// (GLOSSARY: In-water window; ADR-0005).
///
/// This ticket pins the value type only; detecting segments from samples and
/// computing derived summaries are owned by the dive editing rules (#38).
public struct InWaterWindow: Hashable, Sendable, Codable {
    /// The surface threshold: samples deeper than 750 mm are in-water.
    public static let defaultSurfaceThreshold = Depth(millimetres: 750)

    /// One contiguous in-water sample segment, expressed as inclusive 0-based
    /// sample indices into the source record's sample series.
    public struct Segment: Hashable, Sendable, Codable {
        public var startSampleIndex: Int
        public var endSampleIndex: Int

        public init(startSampleIndex: Int, endSampleIndex: Int) {
            self.startSampleIndex = startSampleIndex
            self.endSampleIndex = endSampleIndex
        }
    }

    public var segments: [Segment]

    public init(segments: [Segment] = []) {
        self.segments = segments
    }
}
