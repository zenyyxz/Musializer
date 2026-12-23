import AVFoundation
import Foundation
import Observation
#if os(iOS)
import Accelerate
import MediaToolbox
#endif

/// Computes real-time frequency spectrum bands (cava-style) AND applies a real 5-band
/// peaking biquad EQ ([60 Hz, 230 Hz, 910 Hz, 3.6 kHz, 12 kHz]) directly inside an
/// MTAudioProcessingTap on local AVPlayerItems.
@MainActor
@Observable
final class AudioSpectrumAnalyzer {
    var bands: [Float]
    var isLiveFFTActive: Bool = false

    let maxBandCount: Int = 36
    private var currentEQGains: [Float] = [0, 0, 0, 0, 0]
    #if os(iOS)
    private var activeContext: FFTProcessorContext?
    #endif

    init() {
        self.bands = Array(repeating: 0, count: 36)
    }

    func reset() {
        isLiveFFTActive = false
        bands = Array(repeating: 0, count: maxBandCount)
        #if os(iOS)
        activeContext = nil
        #endif
    }

    func updateEQGains(_ gains: [Float]) {
        guard gains.count == 5 else { return }
        currentEQGains = gains
        #if os(iOS)
        activeContext?.updateEQGains(gains)
        #endif
    }

    func updateBands(_ newBands: [Float]) {
        let hasSignal = newBands.contains { $0 > 0.02 }
        if hasSignal {
            self.isLiveFFTActive = true
        }
        self.bands = newBands
    }

    func resample(to count: Int, sensitivity: Double = 1.0) -> [Float] {
        guard count > 0 else { return [] }
        guard !bands.isEmpty else { return Array(repeating: 0, count: count) }
        let gain = Float(min(max(sensitivity, 0.35), 2.5))
        return (0..<count).map { i in
            let pos = Float(i) / Float(max(count - 1, 1)) * Float(bands.count - 1)
            let lo = Int(pos.rounded(.down))
            let hi = min(lo + 1, bands.count - 1)
            let frac = pos - Float(lo)
            let interpolated = bands[lo] * (1 - frac) + bands[hi] * frac
            return min(max(interpolated * gain, 0), 1)
        }
    }

    #if os(iOS)
    func attachTap(to playerItem: AVPlayerItem, asset: AVAsset) async {
        reset()

        guard let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
              let audioTrack = audioTracks.first else {
            return
        }

        let context = FFTProcessorContext(bandCount: maxBandCount, initialEQGains: currentEQGains) { [weak self] magnitudes in
            Task { @MainActor [weak self] in
                self?.updateBands(magnitudes)
            }
        }
        self.activeContext = context

        let unmanaged = Unmanaged.passRetained(context).toOpaque()

        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: unmanaged,
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<FFTProcessorContext>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<FFTProcessorContext>.fromOpaque(storage).takeUnretainedValue()
                ctx.configureFormat(processingFormat.pointee)
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    numberFramesOut
                )
                guard status == noErr, numberFramesOut.pointee > 0 else { return }

                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<FFTProcessorContext>.fromOpaque(storage).takeUnretainedValue()
                ctx.process(bufferList: bufferListInOut, frameCount: Int(numberFramesOut.pointee))
            }
        )

        var tap: MTAudioProcessingTap?
        let createStatus = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PreEffects,
            &tap
        )
        guard createStatus == noErr, let tap else {
            Unmanaged<FFTProcessorContext>.fromOpaque(unmanaged).release()
            return
        }

        let inputParams = AVMutableAudioMixInputParameters(track: audioTrack)
        inputParams.audioTapProcessor = tap

        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [inputParams]
        playerItem.audioMix = audioMix
    }
    #else
    func attachTap(to playerItem: AVPlayerItem, asset: AVAsset) async {
        reset()
    }
    #endif
}

#if os(iOS)
private struct BiquadFilter {
    var b0: Float = 1
    var b1: Float = 0
    var b2: Float = 0
    var a1: Float = 0
    var a2: Float = 0
    var z1: Float = 0
    var z2: Float = 0

    mutating func configurePeaking(freq: Float, gainDB: Float, q: Float, sampleRate: Float) {
        let clampedSR = max(sampleRate, 8000)
        let clampedFreq = min(max(freq, 20), clampedSR * 0.45)
        let a = powf(10, gainDB / 40.0)
        let w0 = 2.0 * Float.pi * clampedFreq / clampedSR
        let alpha = sinf(w0) / (2.0 * q)
        let cosW0 = cosf(w0)

        let b0r = 1.0 + alpha * a
        let b1r = -2.0 * cosW0
        let b2r = 1.0 - alpha * a
        let a0r = 1.0 + alpha / a
        let a1r = -2.0 * cosW0
        let a2r = 1.0 - alpha / a

        b0 = b0r / a0r
        b1 = b1r / a0r
        b2 = b2r / a0r
        a1 = a1r / a0r
        a2 = a2r / a0r
    }

    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

private final class FFTProcessorContext: @unchecked Sendable {
    let bandCount: Int
    let fftSize: Int = 1024
    let halfSize: Int = 512
    var sampleRate: Float = 44100
    var channelCount: Int = 2
    var isFloatFormat: Bool = true
    var isNonInterleaved: Bool = true

    private let eqFrequencies: [Float] = [60, 230, 910, 3600, 12000]
    private var eqGains: [Float] = [0, 0, 0, 0, 0]
    private var eqNeedsUpdate: Bool = true
    private var eqBypassed: Bool = true
    private var filters: [[BiquadFilter]] = []
    private let eqLock = NSLock()

    private var fftSetup: FFTSetup?
    private var window: [Float]
    private var monoSamples: [Float]
    private var realIn: [Float]
    private var imagIn: [Float]
    private var magnitudes: [Float]
    private var smoothedBands: [Float]
    private var frameCounter: Int = 0
    private let onUpdate: @Sendable ([Float]) -> Void

    init(bandCount: Int, initialEQGains: [Float], onUpdate: @escaping @Sendable ([Float]) -> Void) {
        self.bandCount = bandCount
        self.onUpdate = onUpdate
        if initialEQGains.count == 5 {
            self.eqGains = initialEQGains
            self.eqBypassed = initialEQGains.allSatisfy { abs($0) < 0.05 }
        }
        let log2n = vDSP_Length(log2(Double(fftSize)))
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&self.window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        self.monoSamples = [Float](repeating: 0, count: fftSize)
        self.realIn = [Float](repeating: 0, count: halfSize)
        self.imagIn = [Float](repeating: 0, count: halfSize)
        self.magnitudes = [Float](repeating: 0, count: halfSize)
        self.smoothedBands = [Float](repeating: 0, count: bandCount)
        self.filters = Array(repeating: Array(repeating: BiquadFilter(), count: 5), count: 2)
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    func configureFormat(_ asbd: AudioStreamBasicDescription) {
        eqLock.lock()
        self.sampleRate = Float(asbd.mSampleRate)
        self.channelCount = max(Int(asbd.mChannelsPerFrame), 1)
        self.isFloatFormat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        self.isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        if filters.count < self.channelCount {
            filters = Array(repeating: Array(repeating: BiquadFilter(), count: 5), count: self.channelCount)
        }
        eqNeedsUpdate = true
        eqLock.unlock()
    }

    func updateEQGains(_ gains: [Float]) {
        guard gains.count == 5 else { return }
        eqLock.lock()
        eqGains = gains
        eqBypassed = gains.allSatisfy { abs($0) < 0.05 }
        eqNeedsUpdate = true
        eqLock.unlock()
    }

    private func rebuildFiltersIfNeeded() {
        eqLock.lock()
        let needs = eqNeedsUpdate
        let gains = eqGains
        let bypassed = eqBypassed
        if needs { eqNeedsUpdate = false }
        eqLock.unlock()

        guard needs, !bypassed else { return }
        for ch in 0..<filters.count {
            for b in 0..<5 {
                filters[ch][b].configurePeaking(freq: eqFrequencies[b], gainDB: gains[b], q: 1.15, sampleRate: sampleRate)
            }
        }
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard frameCount > 0 else { return }

        rebuildFiltersIfNeeded()

        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        guard let firstBuf = abl.first, let rawData = firstBuf.mData else { return }
        let nonInterleaved = abl.count > 1 || isNonInterleaved

        // 1. Apply 5-band biquad EQ in-place (Float32 or Int16)
        if !eqBypassed {
            if isFloatFormat {
                if nonInterleaved {
                    for ch in 0..<min(abl.count, filters.count) {
                        guard let chData = abl[ch].mData else { continue }
                        let ptr = chData.assumingMemoryBound(to: Float.self)
                        for i in 0..<frameCount {
                            var s = ptr[i]
                            for b in 0..<5 { s = filters[ch][b].process(s) }
                            ptr[i] = max(min(s, 1.0), -1.0)
                        }
                    }
                } else {
                    let ptr = rawData.assumingMemoryBound(to: Float.self)
                    let chCount = min(max(channelCount, 1), filters.count)
                    for i in 0..<frameCount {
                        for ch in 0..<chCount {
                            let idx = i * channelCount + ch
                            var s = ptr[idx]
                            for b in 0..<5 { s = filters[ch][b].process(s) }
                            ptr[idx] = max(min(s, 1.0), -1.0)
                        }
                    }
                }
            }
        }

        // 2. Throttle FFT slightly (~25-30 fps)
        frameCounter += 1
        if frameCounter % 2 != 0 { return }
        guard let fftSetup else { return }

        let samplesToCopy = min(frameCount, fftSize)
        if isFloatFormat {
            if nonInterleaved {
                let leftPtr = rawData.assumingMemoryBound(to: Float.self)
                if abl.count >= 2, let rightData = abl[1].mData {
                    let rightPtr = rightData.assumingMemoryBound(to: Float.self)
                    for i in 0..<samplesToCopy {
                        monoSamples[i] = 0.5 * (leftPtr[i] + rightPtr[i])
                    }
                } else {
                    for i in 0..<samplesToCopy {
                        monoSamples[i] = leftPtr[i]
                    }
                }
            } else {
                let ptr = rawData.assumingMemoryBound(to: Float.self)
                let ch = max(channelCount, 1)
                for i in 0..<samplesToCopy {
                    if ch >= 2 {
                        monoSamples[i] = 0.5 * (ptr[i * ch] + ptr[i * ch + 1])
                    } else {
                        monoSamples[i] = ptr[i]
                    }
                }
            }
        } else {
            // Int16 PCM fallback
            let scale: Float = 1.0 / 32768.0
            if nonInterleaved {
                let leftPtr = rawData.assumingMemoryBound(to: Int16.self)
                if abl.count >= 2, let rightData = abl[1].mData {
                    let rightPtr = rightData.assumingMemoryBound(to: Int16.self)
                    for i in 0..<samplesToCopy {
                        monoSamples[i] = 0.5 * (Float(leftPtr[i]) + Float(rightPtr[i])) * scale
                    }
                } else {
                    for i in 0..<samplesToCopy {
                        monoSamples[i] = Float(leftPtr[i]) * scale
                    }
                }
            } else {
                let ptr = rawData.assumingMemoryBound(to: Int16.self)
                let ch = max(channelCount, 1)
                for i in 0..<samplesToCopy {
                    if ch >= 2 {
                        monoSamples[i] = 0.5 * (Float(ptr[i * ch]) + Float(ptr[i * ch + 1])) * scale
                    } else {
                        monoSamples[i] = Float(ptr[i]) * scale
                    }
                }
            }
        }

        if samplesToCopy < fftSize {
            for i in samplesToCopy..<fftSize {
                monoSamples[i] = 0
            }
        }

        vDSP_vmul(monoSamples, 1, window, 1, &monoSamples, 1, vDSP_Length(fftSize))

        realIn.withUnsafeMutableBufferPointer { realBuf in
            imagIn.withUnsafeMutableBufferPointer { imagBuf in
                var split = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                monoSamples.withUnsafeBufferPointer { monoPtr in
                    monoPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfSize) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(halfSize))
                    }
                }
                let log2n = vDSP_Length(log2(Double(fftSize)))
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(halfSize))
            }
        }

        let minFreq: Float = 45
        let maxFreq: Float = min(14000, sampleRate * 0.48)
        let logMin = log10(minFreq)
        let logMax = log10(maxFreq)
        let freqPerBin = sampleRate / Float(fftSize)

        var newBands = [Float](repeating: 0, count: bandCount)
        for b in 0..<bandCount {
            let f0 = pow(10, logMin + (logMax - logMin) * Float(b) / Float(bandCount))
            let f1 = pow(10, logMin + (logMax - logMin) * Float(b + 1) / Float(bandCount))
            let bin0 = max(1, min(halfSize - 1, Int(f0 / freqPerBin)))
            let bin1 = max(bin0 + 1, min(halfSize, Int(ceil(f1 / freqPerBin))))

            var peak: Float = 0
            for k in bin0..<bin1 {
                let mag = sqrtf(max(magnitudes[k], 0))
                if mag > peak { peak = mag }
            }

            let db = 20 * log10f(max(peak / Float(fftSize), 1e-5))
            let normalized = min(max((db + 62) / 50, 0), 1)

            let prev = smoothedBands[b]
            if normalized > prev {
                smoothedBands[b] = prev * 0.22 + normalized * 0.78
            } else {
                smoothedBands[b] = prev * 0.72 + normalized * 0.28
            }
            newBands[b] = smoothedBands[b]
        }

        onUpdate(newBands)
    }
}
#endif
