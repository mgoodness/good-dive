import Foundation

extension Data {
    init(hex: String) {
        let cleaned = hex.filter { !$0.isWhitespace }
        precondition(cleaned.count % 2 == 0, "hex string must have an even number of digits")
        var bytes: [UInt8] = []
        bytes.reserveCapacity(cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else {
                fatalError("invalid hex string: \(hex)")
            }
            bytes.append(byte)
            index = next
        }
        self = Data(bytes)
    }

    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
