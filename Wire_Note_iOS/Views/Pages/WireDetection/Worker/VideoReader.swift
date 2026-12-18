import AVFoundation
import Foundation
import UIKit

protocol VideoReaderDelegate: AnyObject {
    func videoBufferReaderDidFinishReading(buffers: [CVImageBuffer])
    func audioBufferReaderDidFinishReading(buffers: [CMSampleBuffer])
}

enum VideoReaderError: Error {
    case noVideoTrack
    case noAudioTrack
    case cannotAddVideoOutput
    case cannotAddAudioOutput
    case invalidURL
}

class VideoReader {
    weak var delegate: VideoReaderDelegate?

    // video properties
    var framerate: Float
    var duration: CMTime
    var videoSize: CGSize
    var totalFrames: Int
    var orientation: CGAffineTransform

    // asset
    private var asset: AVAsset
    private var reader: AVAssetReader

    private var isReaderStarted = false
    private var isJobCancelled = false

    // video
    private var videoTrack: AVAssetTrack
    private let videoOutput: AVAssetReaderTrackOutput
    private let outputSettings: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
    ]
    private let bufferReadingQueue = DispatchQueue(label: "com.wirenote.bufferReadingQueue")

    var isReadingVideoBuffer = false
    var isAllVideoBuffersRead = false

    // audio
    private var audioTrack: AVAssetTrack
    private let audioOutput: AVAssetReaderTrackOutput
    private let audioBufferReadingQueue = DispatchQueue(label: "com.wirenote.audioBufferReadingQueue")

    var isReadingAudioBuffer = false
    var isAllAudioBuffersRead = false

    init(url: URL) async throws {
        guard FileManager.default.fileExists(atPath: url.path)
        else {
            throw VideoReaderError.invalidURL
        }

        let asset = AVAsset(url: url)
        self.asset = asset

        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw VideoReaderError.noVideoTrack
        }
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            throw VideoReaderError.noVideoTrack
        }
        self.videoTrack = videoTrack
        self.audioTrack = audioTrack

        let framerate = try await videoTrack.load(.nominalFrameRate)
        self.framerate = framerate
        duration = try await asset.load(.duration)
        videoSize = try await videoTrack.load(.naturalSize)
        totalFrames = Int(duration.seconds * Double(framerate))
        orientation = try await videoTrack.load(.preferredTransform)

        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: outputSettings)
        let audioOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
        self.videoOutput = videoOutput
        self.audioOutput = audioOutput

        let reader = try AVAssetReader(asset: asset)
        self.reader = reader
        reader.timeRange = CMTimeRange(start: .zero, duration: duration)
        reader.timeRange.duration = duration
        if reader.canAdd(videoOutput) {
            reader.add(videoOutput)
        } else {
            throw VideoReaderError.cannotAddVideoOutput
        }
        if reader.canAdd(audioOutput) {
            reader.add(audioOutput)
        } else {
            throw VideoReaderError.cannotAddAudioOutput
        }
    }

    func readBuffers() {
        if !isReaderStarted {
            reader.startReading()
            isReaderStarted = true
        }
        readVideoBuffers()
        readAudioBuffers()
    }

    func readVideoBuffers() {
        if isReadingVideoBuffer || isAllVideoBuffersRead {
            return
        }
        isReadingVideoBuffer = true
        bufferReadingQueue.async {
            let MAX_BUFFER_FRAMES = 50
            var buffers: [CVImageBuffer] = []
            while let sampleBuffer = self.videoOutput.copyNextSampleBuffer() {
                if self.isJobCancelled {
                    self.cancelReading()
                    return
                }
                guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                    continue
                }
                let image = UIImage(pixelBuffer: imageBuffer)
                let rotatedImage = image?.transformed(by: self.orientation)
                guard let rotatedPixelBuffer = rotatedImage?.pixelBuffer() else {
                    print("Can't create rotatedPixelBuffer")
                    continue
                }
                buffers.append(rotatedPixelBuffer)
                if buffers.count >= MAX_BUFFER_FRAMES {
                    self.readVideoComplete(buffers: buffers)
                    return
                }
            }
            self.isAllVideoBuffersRead = true
            self.readVideoComplete(buffers: buffers)
        }
    }

    func readAudioBuffers() {
        if isReadingAudioBuffer || isAllAudioBuffersRead {
            return
        }
        isReadingVideoBuffer = true
        audioBufferReadingQueue.async {
            let MAX_BUFFER_FRAMES = 50
            var buffers: [CMSampleBuffer] = []
            while let audioSampleBuffer = self.audioOutput.copyNextSampleBuffer() {
                if self.isJobCancelled {
                    self.cancelReading()
                    return
                }
                buffers.append(audioSampleBuffer)
                if buffers.count >= MAX_BUFFER_FRAMES {
                    self.readAudioComplete(buffers: buffers)
                    return
                }
            }
            self.isAllAudioBuffersRead = true
            self.readAudioComplete(buffers: buffers)
        }
    }

    private func readVideoComplete(buffers: [CVImageBuffer]) {
        isReadingVideoBuffer = false
        delegate?.videoBufferReaderDidFinishReading(buffers: buffers)
    }

    private func readAudioComplete(buffers: [CMSampleBuffer]) {
        isReadingAudioBuffer = false
        delegate?.audioBufferReaderDidFinishReading(buffers: buffers)
    }

    func cancelReading() {
        isJobCancelled = true
        reader.cancelReading()
    }
}
