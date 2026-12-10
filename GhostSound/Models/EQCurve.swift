import Foundation

struct EQCurve: Codable, Equatable {
    var gains = Array(repeating: Float(0), count: 10)
    var preamp: Float = 0
    static let frequencies: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let names = ["Flat", "Bass Boost", "Hip Hop", "Electronic", "Vocal"]
    static func preset(_ name: String) -> EQCurve {
        let bands: [Float]
        switch name {
        case "Bass Boost": bands = [6,5,4,2,0,0,0,0,0,0]
        case "Hip Hop": bands = [4,5,3,1,-2,-1,1,2,3,2]
        case "Electronic": bands = [4,3,1,-2,-2,0,1,3,4,3]
        case "Vocal": bands = [-4,-3,-2,-1,1,3,4,2,1,0]
        default: bands = Array(repeating: 0, count: 10)
        }
        return EQCurve(gains: bands, preamp: -(bands.max() ?? 0))
    }
}
