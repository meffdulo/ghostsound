import Foundation

enum Luminance {
    static func grid(_ pixels: [UInt8], columns: Int, intensity: Double) -> String {
        guard columns > 0 else { return "" }
        let rows = pixels.count / columns
        let ramp = Array(" .:-=+*#%@")
        return (0..<rows).map { row in
            String(pixels[(row*columns)..<((row+1)*columns)].map { byte in
                ramp[Int(pow(Double(byte)/255,1/max(0.1,intensity))*Double(ramp.count-1))]
            })
        }.joined(separator:"\n")
    }
}
