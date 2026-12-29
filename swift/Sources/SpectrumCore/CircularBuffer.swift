import Foundation

/// Fixed-size circular ring buffer holding the most recent mono PCM audio samples.
///
/// Non-finite sample values (`NaN`, `±Infinity`) are sanitized to `0.0` on write so
/// downstream FFT and envelope state cannot be poisoned by malformed input.
public struct CircularBuffer: Sendable {
    /// Maximum number of samples retained by the buffer.
    public let capacity: Int
    private var buffer: [Float]
    private var writeIndex: Int = 0
    private var count: Int = 0

    /// Creates a zero-initialized ring buffer with the given sample capacity.
    public init(capacity: Int = 2048) {
        self.capacity = max(1, capacity)
        self.buffer = [Float](repeating: 0.0, count: self.capacity)
    }

    /// Appends new mono PCM samples from an array into the buffer.
    public mutating func push(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        samples.withUnsafeBufferPointer { push($0) }
    }

    /// Appends new mono PCM samples from a contiguous buffer pointer without allocating.
    public mutating func push(_ samples: UnsafeBufferPointer<Float>) {
        let length = samples.count
        guard length > 0 else { return }

        if length >= capacity {
            let start = length - capacity
            for i in 0..<capacity {
                let s = samples[start + i]
                buffer[i] = s.isFinite ? s : 0.0
            }
            writeIndex = 0
            count = capacity
            return
        }

        for i in 0..<length {
            let s = samples[i]
            buffer[writeIndex] = s.isFinite ? s : 0.0
            writeIndex += 1
            if writeIndex == capacity {
                writeIndex = 0
            }
        }
        count = min(capacity, count + length)
    }

    /// Copies the most recent `capacity` samples in chronological order (oldest to newest)
    /// into `output` without allocating. Zero-pads the leading region when under-filled.
    ///
    /// - Parameter output: Destination array. Resized to `capacity` only if its length differs.
    public func copyLatest(into output: inout [Float]) {
        if output.count != capacity {
            output = [Float](repeating: 0.0, count: capacity)
        }
        if count == 0 {
            for i in 0..<capacity {
                output[i] = 0.0
            }
            return
        }

        if count < capacity {
            let start = capacity - count
            for i in 0..<start {
                output[i] = 0.0
            }
            for i in 0..<count {
                output[start + i] = buffer[i]
            }
        } else {
            let firstChunk = capacity - writeIndex
            for i in 0..<firstChunk {
                output[i] = buffer[writeIndex + i]
            }
            for i in 0..<writeIndex {
                output[firstChunk + i] = buffer[i]
            }
        }
    }

    /// Returns a newly allocated snapshot of the most recent `capacity` samples in
    /// chronological order (oldest to newest), zero-padded at the beginning if not yet full.
    public func snapshot() -> [Float] {
        var result = [Float](repeating: 0.0, count: capacity)
        copyLatest(into: &result)
        return result
    }

    /// Resets the buffer contents and write cursor to zeroes.
    public mutating func clear() {
        for i in 0..<capacity {
            buffer[i] = 0.0
        }
        writeIndex = 0
        count = 0
    }
}
