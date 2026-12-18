import AVFoundation
import Foundation
import UIKit

enum VideoWritterError: Error {
    case writterNotInitialized
    case processingFailed
}

protocol VideoWritterDelegate: AnyObject {
//    func videoWritterDidFinishWritingVideoBuffers()
//    func videoWritterDidFinishWritingAudioBuffers()
    func videoWritterDidFinishWritingVideo()
    func videoWritterDidFinishWritingFile()
}

class VideoWritter {
    weak var delegate: VideoWritterDelegate?

    // video properties
    private var fps: CMTimeScale = 30
    private var orientation: CGAffineTransform = .identity

    // asset
    private var writer: AVAssetWriter?
    private var isWritterStarted = false

    // video
    private var videoInput: AVAssetWriterInput?
    private var videoBuffers: [CVPixelBuffer] = []
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private let bufferWritingQueue = DispatchQueue(label: "com.wirenote.bufferWritingQueue")
    private var isWritingVideo = false
    private var isWriteVideoFinished = false

    private var frameCount = 0

    // audio
    private var audioInput: AVAssetWriterInput?
    private let audioWritingQueue = DispatchQueue(label: "com.wirenote.videoWritingQueue")
    private var isWritingAudio = false
    private var isWriteAudioFinished = false

    func updateVideoSettings(outputURL: URL, videoSize: CGSize, fps: CMTimeScale, orientation: CGAffineTransform) throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        self.fps = fps
        self.orientation = orientation

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: videoSize.width,
            AVVideoHeightKey: videoSize.height,
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil)

        videoInput.transform = orientation
        videoInput.expectsMediaDataInRealTime = true

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.add(videoInput)
        writer.add(audioInput)
        self.writer = writer
        self.videoInput = videoInput
        self.audioInput = audioInput

        let sourcePixelBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32ARGB),
            kCVPixelBufferWidthKey as String: videoSize.width,
            kCVPixelBufferHeightKey as String: videoSize.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ]
        pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: sourcePixelBufferAttributes)
    }

    func start() throws {
        guard let writer = writer else {
            throw VideoWritterError.writterNotInitialized
        }
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
    }

    func finish() throws {
        guard let writer = writer,
              let videoInput = videoInput,
              let audioInput = audioInput
        else {
            throw VideoWritterError.writterNotInitialized
        }
        videoInput.markAsFinished()
        audioInput.markAsFinished()
        writer.finishWriting {
            self.delegate?.videoWritterDidFinishWritingFile()
        }
    }

    func writeBuffers(buffer: CVPixelBuffer, orientation: CGAffineTransform) throws {
        if !isWritterStarted {
            isWritterStarted = true
            try start()
        }
        writeVideoBuffers(buffer: buffer, orientation: orientation)
        writeAudioBuffers()
    }

    func writeAudioBuffers(buffer: CMSampleBuffer) {
        if isWritingAudio {
            return
        }
        isWritingAudio = true
        isWriteAudioFinished = false
        audioWritingQueue.async {
            guard let audioInput = self.audioInput else {
                print("Audio input is nil")
                return
            }
            while audioInput.isReadyForMoreMediaData {
                audioInput.append(buffer)
            }
            
            self.isWritingAudio = false
            self.isWriteAudioFinished = true
            self.checkFinish()
        }
    }

    func writeVideoBuffers(buffer: CVPixelBuffer, orientation: CGAffineTransform) {
        videoBuffers.append(buffer)
        if isWritingVideo {
            return
        }
        isWritingVideo = true
        isWriteVideoFinished = false
        bufferWritingQueue.async {
            while !self.videoBuffers.isEmpty {
                let frame = self.videoBuffers.removeFirst()

                let image = UIImage(pixelBuffer: frame)
                let rotatedImage = image?.transformed(by: orientation)
                guard let rotatedFrame = rotatedImage?.pixelBuffer() else {
                    print("Can't create rotatedPixelBuffer")
                    continue
                }

                guard let adapter = self.pixelBufferAdaptor else {
                    print("[writer] pixel buffer adaptor not initialized")
                    continue
                }
                let presentationTime = CMTime(value: CMTimeValue(self.frameCount), timescale: self.fps)
                let success = adapter.append(rotatedFrame, withPresentationTime: presentationTime)
                if !success {
                    print("[writer] failed to append frame")
                    let error = self.writer?.error
                    print("[writer] error: \(error?.localizedDescription ?? "unknown error")")
                } else {
//                    print("[writer] frame appended")
                }
                self.frameCount += 1
            }
            self.isWritingVideo = false
            self.isWriteVideoFinished = true
            self.checkFinish()
            
        }
    }
    
    private func checkFinish(){
        if isWriteVideoFinished && isWriteAudioFinished{
            self.delegate?.videoWritterDidFinishWritingVideo()
        }
    }
}
