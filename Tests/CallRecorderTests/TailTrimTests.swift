import Testing
import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
@testable import CallRecorder

/// After a call ends by itself, the grace period's recording is cut off every track, all at the
/// same moment, even when the screen track stopped earlier than the audio.
@Suite struct TailTrimTests {
    func audio(_ url: URL, seconds: Double) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let f = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000,
                                                            AVNumberOfChannelsKey: 1])
        let n = AVAudioFrameCount(seconds * 48_000)
        let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n)!
        b.frameLength = n
        for i in 0..<Int(n) { b.floatChannelData![0][i] = Float(sin(Double(i) / 20)) * 0.2 }
        try f.write(from: b)
    }

    /// A screen track with one frame a second for `seconds`.
    func video(_ url: URL, seconds: Int) async throws {
        let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
                                                                           AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        w.add(input)
        w.startWriting()
        w.startSession(atSourceTime: .zero)
        for s in 0...seconds {
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &pb)
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            a.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(s), timescale: 1))
        }
        input.markAsFinished()
        await w.finishWriting()
    }

    func length(_ url: URL) async -> Double {
        CMTimeGetSeconds((try? await AVURLAsset(url: url).load(.duration)) ?? .zero)
    }

    @Test func cutsEveryTrackAtTheSameMoment() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trim-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try audio(dir.appendingPathComponent("mic.m4a"), seconds: 60)
        try audio(dir.appendingPathComponent("system.m4a"), seconds: 59.5)
        try await video(dir.appendingPathComponent("screen.mp4"), seconds: 40)   // stopped changing at 41 s
        // The call went quiet 45 s before the stop: keep up to 15 s (from the first track's start).
        let cut = await TailTrim.trim(dir: dir, seconds: 45, offsets: ["mic": 0, "system": 0.5, "video": 1])
        #expect(Set(cut) == ["mic.m4a", "system.m4a", "screen.mp4"])
        #expect(abs(await length(dir.appendingPathComponent("mic.m4a")) - 15) < 0.2)
        #expect(abs(await length(dir.appendingPathComponent("system.m4a")) - 14.5) < 0.2)
        #expect(abs(await length(dir.appendingPathComponent("screen.mp4")) - 14) < 1.1)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(".trim-mic.m4a").path))
    }

    @Test func aScreenTrackThatEndedBeforeTheCutIsLeftAlone() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trim-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try audio(dir.appendingPathComponent("mic.m4a"), seconds: 60)
        try await video(dir.appendingPathComponent("screen.mp4"), seconds: 5)
        let cut = await TailTrim.trim(dir: dir, seconds: 30, offsets: [:])
        #expect(cut == ["mic.m4a"])
        #expect(abs(await length(dir.appendingPathComponent("screen.mp4")) - 5) < 1.1)
    }

    @Test func nothingIsCutWhenThereIsNoWait() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trim-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try audio(dir.appendingPathComponent("mic.m4a"), seconds: 10)
        #expect(await TailTrim.trim(dir: dir, seconds: 0, offsets: [:]).isEmpty)
        #expect(abs(await length(dir.appendingPathComponent("mic.m4a")) - 10) < 0.2)
    }
}

@Suite struct TailToTrimTests {
    @Test func cutsTheWaitLessTheMargin() {
        #expect(AppController.tailToTrim(quiet: 46, grace: 45) == 42)
        #expect(AppController.tailToTrim(quiet: 3, grace: 45) == 0)
    }
    @Test func aLongGapCutsNoMoreThanTheWait() {
        // A slow status check: cut the wait, never more.
        #expect(AppController.tailToTrim(quiet: 600, grace: 45) == 51)
        #expect(AppController.tailToTrim(quiet: .infinity, grace: 45) == 0)
    }
}
