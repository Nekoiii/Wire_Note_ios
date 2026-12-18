//
import AVFoundation
import Foundation
import UIKit
import Vision

typealias progressHandler = (Float, Error?) -> Void

enum WireDetectionError: Error {
    case invalidURL
    case processingFailed
    case cancelled
    case noVideoTrack
    case cannotAddReaderOutput
    case detectionFailed
}

extension WireDetectionError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .processingFailed:
            return "Processing failed"
        case .cancelled:
            return "Processing cancelled"
        case .noVideoTrack:
            return "No video track found"
        case .cannotAddReaderOutput:
            return "Cannot add reader output"
        case .detectionFailed:
            return "Yolo detection failed"
        }
    }
}

class WireDetectionWorker {
    private let wireDetector = WireDetector()

    // video properties
    private var videoSize: CGSize { return videoReader.videoSize }
    private var totalFrames: Int { return videoReader.totalFrames }
    private var fps: CMTimeScale { return Int32(videoReader.framerate) }
    private var orientation: CGAffineTransform { return videoReader.orientation }

    // reader, renderer, writer
    private let videoReader: VideoReader
    private let renderer = VideoRenderer()
    private let videoWritter = VideoWritter()
    
    var isProcessing = false
    private var isJobCancelled = false

    // thread for processing frames
    private let bufferProcessingQueue = DispatchQueue(label: "bufferProcessingQueue")
    private let PRELOAD_FRAMES = 10
    private let outputURL: URL
    
    // video
    var progressHandler: progressHandler? // handler to report progress
    var unhandledVideoBuffers: [CVImageBuffer] = []
    private var handledVideoBuffersCount = 0

    // audio
    var unhandledAudioBuffers: [CMSampleBuffer] = []

    init(inputURL: URL, outputURL: URL) async throws {
        self.outputURL = outputURL

        videoReader = try await VideoReader(url: inputURL)
        videoReader.delegate = self

        renderer.updateVideoMetadata(videoSize: videoSize, detector: wireDetector)
        renderer.delegate = self

        try videoWritter.updateVideoSettings(outputURL: outputURL, videoSize: videoSize, fps: fps, orientation: orientation)
        videoWritter.delegate = self
    }

    func processVideo(url _: URL, handler: @escaping progressHandler) async throws {
        unhandledVideoBuffers.removeAll()
        progressHandler = handler
        isJobCancelled = false
        videoReader.readBuffers()
    }

    func cancelProcessing() {
        progressHandler?(0, WireDetectionError.cancelled)
        isJobCancelled = true
        unhandledVideoBuffers.removeAll()
        videoReader.cancelReading()
    }

    private func processUnhandledFrames() {
        if isProcessing {
            return
        }
        isProcessing = true
        bufferProcessingQueue.async {
            print("queueFramesForDetection")
            do {
                while !self.unhandledVideoBuffers.isEmpty {
                    if self.isJobCancelled {
                        return
                    }
                    let imageBuffer = self.unhandledVideoBuffers.removeFirst()
                    let startTs = Date().timeIntervalSince1970
                    let result = try self.wireDetector.detect(pixelBuffer: imageBuffer, videoSize: self.videoSize)
                    self.handledVideoBuffersCount += 1
                    let progress = min(Float(self.handledVideoBuffersCount) / Float(self.totalFrames), 0.99)
                    self.progressHandler?(progress, nil)
//                    print("Handled frames: \(self.handledVideoBuffersCount) / \(self.totalFrames)")
//                    print("Detection time: \(Date().timeIntervalSince1970 - startTs)")
                    if self.unhandledVideoBuffers.count < self.PRELOAD_FRAMES {
                        self.videoReader.readBuffers()
                    }
                    self.renderer.appendVideoBuffers(buffer: imageBuffer, result: result)
                }
                while !self.unhandledAudioBuffers.isEmpty {
                    if self.isJobCancelled {
                        return
                    }
                    let buffer = self.unhandledAudioBuffers.removeFirst()
                    self.videoWritter.writeAudioBuffers(buffer: buffer)
                }
                
            } catch {
                self.progressHandler?(0, error)
            }
            self.isProcessing = false
        }
    }
}

// MARK: - videoReaderDelegate

extension WireDetectionWorker: VideoReaderDelegate {
    func videoBufferReaderDidFinishReading(buffers: [CVImageBuffer]) {
        print("videoBufferReaderDidFinishReading")
        unhandledVideoBuffers.append(contentsOf: buffers)
        processUnhandledFrames()
    }

    func audioBufferReaderDidFinishReading(buffers _: [CMSampleBuffer]) {
        print("audioBufferReaderDidFinishReading")
    }
}

extension WireDetectionWorker: VideoRendererDelegate {
    func videoRendererDidFinishRendering(buffer: CVPixelBuffer) {
        do {
            let inverseOrientation = orientation.inverted()
            try videoWritter.writeBuffers(buffer: buffer, orientation: inverseOrientation)
        } catch {
            print("Failed to write frame: \(error)")
        }
    }
}

extension WireDetectionWorker: VideoWritterDelegate {
    var isAllProcessFinished: Bool {
        return videoReader.isAllVideoBuffersRead && videoReader.isAllAudioBuffersRead && !isProcessing && !renderer.isRendering
    }

    func videoWritterDidFinishWritingVideo() {
        if isAllProcessFinished {
            do {
                try videoWritter.finish()
            } catch {
                print("Failed to finish writter: \(error)")
            }
        } else {
//            print("videoWritterDidFinishWritingVideo -- isAllFramesRead: \(videoBufferReader.isAllFramesRead), isProcessing: \(isProcessing), isRendering: \(renderer.isRendering)")
        }
    }

    func videoWritterDidFinishWritingFile() {
        print("videoWritterDidFinishWritingFile")
        progressHandler?(1, nil)
    }
}
