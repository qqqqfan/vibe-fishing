import Foundation

/// Polling windows are not event streams: silence between reads is not a sample.
/// Gemini already has a scoped ready gate; this one covers the other AX hosts.
public struct DesktopEvidenceGate {
    public typealias Observation = GenerationDetector.Observation
    private var readySince: TimeInterval?
    private var last: TimeInterval?
    public init() {}
    public mutating func sample(_ observation: Observation, time: TimeInterval) -> Observation {
        let unknown = Observation(readable: false, stopVisible: false, approvalVisible: false)
        guard time.isFinite, last.map({ time > $0 }) ?? true else { return unknown }
        if let last, time - last > 1.5 { readySince = nil }
        last = time
        guard observation.readable, !observation.stopVisible, !observation.approvalVisible else {
            readySince = nil
            return observation
        }
        if readySince == nil { readySince = time }
        return time - (readySince ?? time) >= 2.5 ? observation : unknown
    }
}
