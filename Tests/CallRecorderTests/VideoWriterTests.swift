import Testing
import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
@testable import CallRecorder

/// The screen video must keep going through everything a call does: switching what is filmed
/// (the meeting window, its picture-in-picture, nothing), odd frames, and a black stretch at the end.
@Suite(.serialized) struct VideoWriterTests {
    func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("videowriter-\(UUID().uuidString).mp4")
    }

    /// A frame of one colour (BGRA), like ScreenCaptureKit sends.
    func frame(_ w: Int = 320, _ h: Int = 180, gray: UInt8 = 200) -> CVPixelBuffer {
        var px: CVPixelBuffer?
        let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs, &px)
        CVPixelBufferLockBaseAddress(px!, [])
        memset(CVPixelBufferGetBaseAddress(px!)!, Int32(gray), CVPixelBufferGetBytesPerRow(px!) * h)
        CVPixelBufferUnlockBaseAddress(px!, [])
        return px!
    }

    func sampleBuffer(_ px: CVPixelBuffer, at t: Double) -> CMSampleBuffer {
        var fd: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: px, formatDescriptionOut: &fd)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 600),
                                        decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: px, formatDescription: fd!,
                                                 sampleTiming: &timing, sampleBufferOut: &sb)
        return sb!
    }

    /// The writer takes frames in real time and drops one it isn't ready for: wait until it is
    /// (a hosted runner encodes in software), up to 2 s.
    func ready(_ w: VideoWriter) async {
        for _ in 0..<200 where !w.isReady { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    func t(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    func info(_ url: URL) async throws -> (seconds: Double, size: CGSize) {
        let a = AVURLAsset(url: url)
        let d = try await a.load(.duration)
        let track = try #require(try await a.loadTracks(withMediaType: .video).first)
        return (CMTimeGetSeconds(d), try await track.load(.naturalSize))
    }

    /// How bright the picture is at `s` seconds (0 black, 255 white), from its middle pixel.
    func brightness(_ url: URL, at s: Double) async throws -> Int {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        let img = try await g.image(at: t(s)).image
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (Int(p[0]) + Int(p[1]) + Int(p[2])) / 3
    }

    @Test func framesMakeAVideoOfTheirLength() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = VideoWriter(url: url)
        for i in 0..<30 { await ready(w); w.append(sampleBuffer(frame(), at: 1000 + Double(i) * 0.1)) }
        await w.finish(end: t(1003))
        #expect(w.failure == nil)
        #expect(w.frames == 30)
        #expect(w.firstPTS == t(1000))
        let i = try await info(url)
        #expect(abs(i.seconds - 3) < 0.15)
        #expect(i.size == CGSize(width: 320, height: 180))
    }

    // The bug: switching to the picture-in-picture ended the file, and the rest of the call was one
    // frozen frame. Now the picture, then black while nothing of the call is on screen, then the
    // picture again, all in one file as long as the call.
    @Test func pictureThenBlackThenPictureAgain() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = VideoWriter(url: url)
        for i in 0..<10 { await ready(w); w.append(frame(gray: 200), at: t(10 + Double(i) * 0.1)) }
        await ready(w); w.appendBlack(at: t(11))
        for i in 0..<10 { await ready(w); w.append(frame(gray: 120), at: t(13 + Double(i) * 0.1)) }
        await ready(w); w.appendBlack(at: t(14.5))
        await w.finish(end: t(16))
        #expect(w.failure == nil)
        #expect(abs(try await info(url).seconds - 6) < 0.15)
        #expect(try await brightness(url, at: 0.5) > 150)       // the call
        #expect(try await brightness(url, at: 2.0) < 30)        // black while away
        #expect(abs(try await brightness(url, at: 3.5) - 120) < 30)   // the call again
        #expect(try await brightness(url, at: 5.5) < 30)        // black held to the end
    }

    @Test func oddFramesAreSkippedNotFatal() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = VideoWriter(url: url)
        w.append(frame(), at: t(5))
        w.append(frame(640, 360), at: t(5.1))   // another size
        w.append(frame(), at: t(4))              // back in time
        w.append(frame(), at: t(5))              // the same time again
        await ready(w); w.append(frame(), at: t(5.2))
        await w.finish()
        #expect(w.failure == nil)
        #expect(w.frames == 2)
        #expect(try await info(url).size == CGSize(width: 320, height: 180))
    }

    @Test func blackBeforeAnyPictureWritesNothing() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = VideoWriter(url: url)
        w.appendBlack(at: t(1))
        await w.finish(end: t(2))
        #expect(w.frames == 0)
        #expect(w.firstPTS == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func framesAfterCloseAreIgnored() async throws {
        let url = tempFile(); defer { try? FileManager.default.removeItem(at: url) }
        let w = VideoWriter(url: url)
        w.append(frame(), at: t(1))
        let writer = w.close(end: t(2))
        #expect(writer != nil)
        #expect(!w.append(frame(), at: t(1.5)))   // a late frame from the stream
        #expect(w.close() == nil)                 // closing twice is harmless
        await w.finish(writer)
        #expect(w.frames == 1)
        #expect(abs(try await info(url).seconds - 1) < 0.15)
    }
}
