import Foundation

/// A playable WAV file: a mono tone of 8 kHz. Each `pitch` gives another file.
func wav(seconds: Double, pitch: Double = 440) -> Data {
    let rate = 8000, count = Int(seconds * Double(rate))
    func bytes(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
    var data = Data("RIFF".utf8) + bytes(36 + count * 2, 4) + Data("WAVEfmt ".utf8)
    data += bytes(16, 4) + bytes(1, 2) + bytes(1, 2) + bytes(rate, 4) + bytes(rate * 2, 4) + bytes(2, 2) + bytes(16, 2)
    data += Data("data".utf8) + bytes(count * 2, 4)
    for sample in 0..<count {
        data += bytes(Int(8000 * sin(2 * .pi * pitch * Double(sample) / Double(rate))), 2)
    }
    return data
}
