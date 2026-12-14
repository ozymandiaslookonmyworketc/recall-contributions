import Testing
import Foundation
import AVFoundation
import CoreMedia
@testable import CallRecorder

/// The audio writer must survive what real microphones do mid-call: the format changing
/// (AirPods connecting), buffers arriving late, and long gaps.
@Suite struct TrackWriterTests {
    /// A buffer of a 440 Hz tone in the given format, stamped at `at` seconds.
    func tone(seconds: Double, rate: Double, channels: UInt32, at: Double) -> CMSampleBuffer {
        let fmt = channels <= 2
            ? AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: channels, interleaved: false)!
            : AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false,
                            channelLayout: AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)!)
        let n = AVAudioFrameCount(seconds * rate)
        let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n)!
        pcm.frameLength = n
        for c in 0..<Int(channels) {
            for i in 0..<Int(n) { pcm.floatChannelData![c][i] = Float(sin(2 * .pi * 440 * Double(i) / rate)) * 0.3 }
        }
        var sb: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(rate)),
                                        presentationTimeStamp: CMTime(seconds: at, preferredTimescale: 48_000), decodeTimeStamp: .invalid)
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
                             formatDescription: fmt.formatDescription, sampleCount: CMItemCount(n), sampleTimingEntryCount: 1,
                             sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sb)
        CMSampleBufferSetDataBufferFromAudioBufferList(sb!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
                                                       flags: 0, bufferList: pcm.audioBufferList)
        return sb!
    }

    func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("trackwriter-\(UUID().uuidString).m4a")
    }

    func duration(_ url: URL) throws -> Double {
        let f = try AVAudioFile(forReading: url)
        return Double(f.length) / f.processingFormat.sampleRate
    }

    @Test func steadyStreamKeepsItsLength() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = TrackWriter(url: url)
        for i in 0..<50 { w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: 100 + Double(i) * 0.1)) }
        await w.finish()
        #expect(w.failure == nil)
        #expect(abs(try duration(url) - 5.0) < 0.2)
    }

    @Test func formatChangeMidCallDoesNotBreakTheFile() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = TrackWriter(url: url)
        var t = 10.0
        // Built-in mic, then AirPods (16 kHz), then a 4-channel interface, then back.
        for (rate, ch) in [(48_000.0, UInt32(1)), (16_000, 1), (44_100, 4), (48_000, 2)] {
            for _ in 0..<10 { w.append(tone(seconds: 0.1, rate: rate, channels: ch, at: t)); t += 0.1 }
        }
        await w.finish()
        #expect(w.failure == nil)
        #expect(abs(try duration(url) - 4.0) < 0.3)
    }

    @Test func gapIsFilledSoTheTrackStaysInStep() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = TrackWriter(url: url)
        for i in 0..<10 { w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: Double(i) * 0.1)) }
        // Nothing for 3 s (a stalled stream), then sound again.
        for i in 0..<10 { w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: 4 + Double(i) * 0.1)) }
        await w.finish()
        #expect(w.failure == nil)
        #expect(abs(try duration(url) - 5.0) < 0.3)
    }

    @Test func veryLongGapDoesNotStallOrFail() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = TrackWriter(url: url)
        for i in 0..<5 { w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: Double(i) * 0.1)) }
        let t0 = Date()
        w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: 2_000))   // 33 minutes later
        #expect(Date().timeIntervalSince(t0) < 5)
        for i in 1..<5 { w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: 2_000 + Double(i) * 0.1)) }
        await w.finish()
        #expect(w.failure == nil)
        #expect(try duration(url) > 0.9)
    }

    @Test func timeGoingBackwardsIsHarmless() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = TrackWriter(url: url)
        for at in [5.0, 5.1, 5.2, 3.0, 3.1, 5.3] { w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: at)) }
        await w.finish()
        #expect(w.failure == nil)
        #expect(abs(try duration(url) - 0.6) < 0.2)
    }

    @Test func unwritableFolderIsReportedNotIgnored() async {
        let w = TrackWriter(url: URL(fileURLWithPath: "/nonexistent-folder/x.m4a"))
        w.append(tone(seconds: 0.1, rate: 48_000, channels: 1, at: 0))
        #expect(w.failure != nil)
    }
}
