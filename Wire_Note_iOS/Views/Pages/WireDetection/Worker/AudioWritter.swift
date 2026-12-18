import AVFoundation
import Foundation
import UIKit

enum AudioWritterError: Error {
    case processingFailed
}

protocol
AudioWritterDelegate: AnyObject {
    func videoWritterDidFinishWritingAudio()
    func videoWritterDidFinishWritingFile()
}
