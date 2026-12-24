import AVFoundation

/// ABVP Connect: re-encodes a video the way WhatsApp does – at most 1280 px on the long side,
/// H.264 at a fixed bitrate (about 11 MB a minute), AAC sound at 96 kbps, HDR colours turned into
/// normal (SDR) colours every phone can show, and the index at the front so it starts playing
/// before it has fully downloaded.
/// The built-in 1280x720 export preset keeps 5–7 Mbps, which is why iPhone videos stayed big.
final class SmallVideoWriter {
    private var reader: AVAssetReader?
    private var writer: AVAssetWriter?
    private(set) var cancelled = false
    private var lastPercent = -1

    func cancel() {
        cancelled = true
        if let r = reader, r.status == .reading {
            r.cancelReading()
        }
    }

    /// `progress` gets 0–100 (whole percents only); `done(true)` once the file at `output` is ready.
    func run(asset: AVAsset,
             output: URL,
             maxSide: CGFloat,
             videoBitRate: Int,
             audioBitRate: Int,
             frameRate: Int?,
             includeAudio: Bool,
             progress: @escaping (Double) -> Void,
             done: @escaping (Bool) -> Void) {
        guard let videoTrack = asset.tracks(withMediaType: .video).first else {
            done(false)
            return
        }
        let audioTrack: AVAssetTrack? = includeAudio ? asset.tracks(withMediaType: .audio).first : nil

        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: asset)
            writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        } catch {
            done(false)
            return
        }
        self.reader = reader
        self.writer = writer
        writer.shouldOptimizeForNetworkUse = true

        // The upright size, after the phone's rotation is applied.
        let upright: CGSize = videoTrack.naturalSize.applying(videoTrack.preferredTransform)
        let srcW: CGFloat = abs(upright.width)
        let srcH: CGFloat = abs(upright.height)
        if srcW < 2 || srcH < 2 {
            done(false)
            return
        }
        let longSide: CGFloat = max(srcW, srcH)
        let scale: CGFloat = min(1, maxSide / longSide)
        // The encoder wants even numbers.
        let outW: Int = Int((srcW * scale / 2).rounded()) * 2
        let outH: Int = Int((srcH * scale / 2).rounded()) * 2

        // Rotation and HDR → SDR are done by a video composition while reading.
        let composition = AVMutableVideoComposition(propertiesOf: asset)
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        if let fps = frameRate, fps > 0 {
            let source: Float = videoTrack.nominalFrameRate
            if source <= 0 || Float(fps) < source {
                composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
            }
        }

        let pixelSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ]
        let videoOut = AVAssetReaderVideoCompositionOutput(videoTracks: [videoTrack], videoSettings: pixelSettings)
        videoOut.videoComposition = composition
        videoOut.alwaysCopiesSampleData = false
        if !reader.canAdd(videoOut) {
            done(false)
            return
        }
        reader.add(videoOut)

        let colour: [String: Any] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ]
        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: videoBitRate,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
            AVVideoAllowFrameReorderingKey: true,
        ]
        var videoSettings: [String: Any] = [:]
        videoSettings[AVVideoCodecKey] = AVVideoCodecType.h264
        videoSettings[AVVideoWidthKey] = outW
        videoSettings[AVVideoHeightKey] = outH
        videoSettings[AVVideoScalingModeKey] = AVVideoScalingModeResizeAspect
        videoSettings[AVVideoColorPropertiesKey] = colour
        videoSettings[AVVideoCompressionPropertiesKey] = compression
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoIn.expectsMediaDataInRealTime = false
        if !writer.canAdd(videoIn) {
            done(false)
            return
        }
        writer.add(videoIn)

        var audioOut: AVAssetReaderTrackOutput? = nil
        var audioIn: AVAssetWriterInput? = nil
        if let track = audioTrack {
            // Read as plain 16-bit stereo 44.1 kHz, whatever the source, so the AAC encoder
            // always gets what it expects.
            var pcm: [String: Any] = [:]
            pcm[AVFormatIDKey] = kAudioFormatLinearPCM
            pcm[AVSampleRateKey] = 44100
            pcm[AVNumberOfChannelsKey] = 2
            pcm[AVLinearPCMBitDepthKey] = 16
            pcm[AVLinearPCMIsFloatKey] = false
            pcm[AVLinearPCMIsBigEndianKey] = false
            pcm[AVLinearPCMIsNonInterleaved] = false
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: pcm)
            out.alwaysCopiesSampleData = false
            var aac: [String: Any] = [:]
            aac[AVFormatIDKey] = kAudioFormatMPEG4AAC
            aac[AVSampleRateKey] = 44100
            aac[AVNumberOfChannelsKey] = 2
            aac[AVEncoderBitRateKey] = audioBitRate
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: aac)
            input.expectsMediaDataInRealTime = false
            if reader.canAdd(out) && writer.canAdd(input) {
                reader.add(out)
                writer.add(input)
                audioOut = out
                audioIn = input
            }
        }

        if !reader.startReading() {
            done(false)
            return
        }
        if !writer.startWriting() {
            reader.cancelReading()
            done(false)
            return
        }
        writer.startSession(atSourceTime: CMTime.zero)

        let seconds: Double = asset.duration.seconds
        let total: Double = seconds.isFinite && seconds > 0.1 ? seconds : 0.1
        let group = DispatchGroup()

        pump(videoIn, videoOut, reader, group, DispatchQueue(label: "abvp.smallvideo.video"), total, progress)
        if let input = audioIn, let out = audioOut {
            pump(input, out, reader, group, DispatchQueue(label: "abvp.smallvideo.audio"), nil, nil)
        }

        group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
            let failed: Bool = reader.status == .failed || writer.status == .failed
            if self.cancelled || failed {
                if writer.status == .writing {
                    writer.cancelWriting()
                }
                done(false)
                return
            }
            writer.finishWriting {
                done(writer.status == .completed)
            }
        }
    }

    /// Copies samples from one reader output into one writer input until it runs out.
    private func pump(_ input: AVAssetWriterInput,
                      _ output: AVAssetReaderOutput,
                      _ reader: AVAssetReader,
                      _ group: DispatchGroup,
                      _ queue: DispatchQueue,
                      _ total: Double?,
                      _ progress: ((Double) -> Void)?) {
        group.enter()
        var finished = false
        input.requestMediaDataWhenReady(on: queue) {
            if finished {
                return
            }
            while input.isReadyForMoreMediaData {
                var stop: Bool = self.cancelled || reader.status != .reading
                var buffer: CMSampleBuffer? = nil
                if !stop {
                    buffer = output.copyNextSampleBuffer()
                    stop = buffer == nil
                }
                if !stop, let buf = buffer {
                    if let length = total, let report = progress {
                        let at: Double = CMSampleBufferGetPresentationTimeStamp(buf).seconds
                        let percent: Int = Int(min(99.0, max(0.0, at / length * 100.0)))
                        if percent != self.lastPercent {
                            self.lastPercent = percent
                            report(Double(percent))
                        }
                    }
                    stop = !input.append(buf)
                }
                if stop {
                    finished = true
                    input.markAsFinished()
                    group.leave()
                    return
                }
            }
        }
    }
}
