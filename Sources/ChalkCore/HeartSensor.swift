import Foundation

/// Reads what a Bluetooth heart rate sensor sends, which is a published standard.
public enum HeartSensor {
    /// Beats per minute, or nil when the strap says it isn't touching skin.
    public static func rate(_ data: Data) -> Double? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2 else { return nil }
        let flags = bytes[0], tellsContact = flags & 0b100 != 0, touches = flags & 0b010 != 0
        if tellsContact, !touches { return nil }
        let rate: Double
        if flags & 1 == 0 { rate = Double(bytes[1]) } else {
            guard bytes.count >= 3 else { return nil }
            rate = Double(UInt16(bytes[1]) | UInt16(bytes[2]) << 8)
        }
        return (25...250).contains(rate) ? rate : nil
    }
}
