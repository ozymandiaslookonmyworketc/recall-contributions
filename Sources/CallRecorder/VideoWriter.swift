import AVFoundation
import CoreMedia
import CoreVideo
import ScreenCaptureKit

/// Writes the screen to an H.264 .mp4 from the stream's own frames.
///
/// Not SCRecordingOutput: that one ends its file for good the moment the stream's content filter
/// changes kind (the meeting window to a part of the display, when the call's picture-in-picture
/// is filmed), so the rest of the call had no video and the player showed the last frame frozen.
/// Here the file only ever sees frames of one size, whatever is filmed, and a filter change is
/// just the next frame.
final class VideoWriter {
    let url: URL
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private(set) var firstPTS: CMTime?
    private(set) var lastPTS: CMTime?
    private(set) var frames = 0
    private(set) var size: (width: Int, height: Int)?
    private var failed = false
    /// Why the video stopped being written; nil while it is fine.
    private(set) var failure: String?
    private var black: CVPixelBuffer?
    private var saidSize = false
    /// Closed for writing (the call stopped): later frames are ignored.
    private var closed = false

    /// The encoder takes another frame now (or hasn't started yet).
    var isReady: Bool { input?.isReadyForMoreMediaData ?? true }

    init(url: URL) { self.url = url }

    /// A frame that holds a new picture. ScreenCaptureKit also sends frames that only say nothing
    /// changed (idle) or that the screen is blank or suspended: those carry no picture to write,
    /// and the last picture is held. A frame without that note (our own) counts as complete.
    static func isComplete(_ sb: CMSampleBuffer) -> Bool {
        guard let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = arr.first?[.status] as? Int else { return true }
        return SCFrameStatus(rawValue: raw) == .complete
    }

    func append(_ sb: CMSampleBuffer) {
        guard sb.isValid, Self.isComplete(sb), let px = sb.imageBuffer else { return }
        append(px, at: sb.presentationTimeStamp)
    }

    /// True if the frame was written.
    @discardableResult
    func append(_ px: CVPixelBuffer, at pts: CMTime) -> Bool {
        guard !failed, !closed, pts.isValid else { return false }
        if let last = lastPTS, CMTimeCompare(pts, last) <= 0 { return false }   // time never goes backwards
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px)
        if writer == nil { guard begin(width: w, height: h, at: pts) else { return false } }
        guard let s = size, s.width == w, s.height == h else {
            // The stream's frame size is fixed; a frame of another size would break the file.
            if !saidSize { saidSize = true; Log.write("video: skipping frames of \(w)x\(h) (the file is \(size.map { "\($0.width)x\($0.height)" } ?? "?"))") }
            return false
        }
        // Real time: a frame the encoder isn't ready for is dropped; the last one is held instead.
        guard let i = input, let a = adaptor, i.isReadyForMoreMediaData else { return false }
        if a.append(px, withPresentationTime: pts) {
            frames += 1
            lastPTS = pts
            return true
        }
        if let e = writer?.error { fail("could not write: \(e.localizedDescription)") }
        return false
    }

    /// A black frame at `pts`, held until the next picture: while nothing of the call is on screen.
    /// Before the first picture there is nothing to hold, and the video simply starts later.
    /// True if it was written, or there is nothing to write it into yet (no retry needed).
    @discardableResult
    func appendBlack(at pts: CMTime) -> Bool {
        guard let s = size else { return true }
        if black == nil {
            var px: CVPixelBuffer?
            let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
            guard CVPixelBufferCreate(kCFAllocatorDefault, s.width, s.height, kCVPixelFormatType_32BGRA, attrs, &px) == kCVReturnSuccess,
                  let px else { return true }
            CVPixelBufferLockBaseAddress(px, [])
            if let base = CVPixelBufferGetBaseAddress(px) {
                memset(base, 0, CVPixelBufferGetBytesPerRow(px) * s.height)
            }
            CVPixelBufferUnlockBaseAddress(px, [])
            black = px
        }
        guard let b = black else { return true }
        return append(b, at: pts) || failed || closed
    }

    private func begin(width w: Int, height h: Int, at pts: CMTime) -> Bool {
        guard w >= 2, h >= 2 else { return false }
        do {
            let wr = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: w,
                AVVideoHeightKey: h,
                AVVideoCompressionPropertiesKey: [
                    // About what SCRecordingOutput wrote: plenty for faces and shared slides.
                    AVVideoAverageBitRateKey: max(1_000_000, min(12_000_000, w * h * 2)),
                    AVVideoMaxKeyFrameIntervalDurationKey: 2,
                    AVVideoAllowFrameReorderingKey: false,
                ] as [String: Any],
            ]
            let i = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            i.expectsMediaDataInRealTime = true
            let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: nil)
            guard wr.canAdd(i) else { throw NSError(domain: "CallRecorder", code: 1) }
            wr.add(i)
            // 10 s fragments, like the sound: a crash or power loss mid-call keeps all but the last few seconds.
            wr.movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: 600)
            guard wr.startWriting() else { throw wr.error ?? NSError(domain: "CallRecorder", code: 2) }
            wr.startSession(atSourceTime: pts)
            writer = wr; input = i; adaptor = a; size = (w, h); firstPTS = pts
            Log.write("screen recording started (\(w)x\(h))")
            return true
        } catch {
            fail("could not start writing: \(error.localizedDescription)")
            return false
        }
    }

    private func fail(_ why: String) {
        failed = true
        failure = why
        Log.callError(url.deletingLastPathComponent(), "screen recording failed: \(why)")
    }

    /// `end`: when the call ended, so the last picture (or black) is held until then instead of the
    /// video stopping at its last frame.
    /// Stops taking frames and ends the file's time at `end`. Call it on the queue the frames come
    /// on (so no frame is half written), then `finish` the returned writer off it.
    func close(end: CMTime? = nil) -> AVAssetWriter? {
        guard !closed else { return nil }
        closed = true
        guard let w = writer, w.status == .writing else { return nil }
        input?.markAsFinished()
        if let end, end.isValid, let last = lastPTS, CMTimeCompare(end, last) > 0 { w.endSession(atSourceTime: end) }
        return w
    }

    func finish(end: CMTime? = nil) async {
        await finish(close(end: end))
    }

    func finish(_ w: AVAssetWriter?) async {
        guard let w else { return }
        await w.finishWriting()
        if w.status == .completed { Log.call(url.deletingLastPathComponent(), "screen recording finished (\(frames) frames)") }
        else { Log.callError(url.deletingLastPathComponent(), "screen recording finish: \(String(describing: w.error))") }
    }
}
