import AVFoundation
import Accelerate

extension EQCurve {
    func apply(to unit: AVAudioUnitEQ) {
        unit.globalGain = min(12,max(-24,preamp))
        for (index, band) in unit.bands.enumerated() {
            band.filterType = .parametric; band.frequency = Self.frequencies[index]; band.bandwidth = 1
            band.gain = gains.indices.contains(index) ? min(12,max(-12,gains[index])) : 0
            band.bypass = false
        }
    }
}

// One analyzer per tap. Only the audio callback accesses the mutable buffers.
final class SpectrumAnalyzer {
    private let setup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))
    private var window = [Float](repeating: 0, count: 1024)
    private var real = [Float](repeating: 0, count: 1024)
    private var imaginary = [Float](repeating: 0, count: 1024)
    private var power = [Float](repeating: 0, count: 512)
    init() { vDSP_hann_window(&window,1024,Int32(vDSP_HANN_NORM)) }
    deinit { if let setup { vDSP_destroy_fftsetup(setup) } }
    func read(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        guard let setup, buffer.frameLength >= 1024, let samples = buffer.floatChannelData?[0] else { return nil }
        vDSP_vmul(samples,1,window,1,&real,1,1024)
        vDSP_vclr(&imaginary,1,1024)
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                vDSP_fft_zip(setup,&split,1,10,FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split,1,&power,1,512)
            }
        }
        return (0..<32).map { index in
            let low = min(511,Int(pow(512.0,Double(index)/32)))
            let high = min(512,max(low+1,Int(pow(512.0,Double(index+1)/32))))
            let peak = power[low..<high].max() ?? 0
            return max(0,min(1,(10*log10(max(peak/262144,1e-8))+68)/68))
        }
    }
}
