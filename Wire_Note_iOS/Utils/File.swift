import Foundation

let defaultOnSuccess: (URL) -> URL = { url in url }

let defaultOnFailure: (String) -> Void = { path in print("File error at path: \(path)") }

func checkFileExist(at url: URL, onSuccess: ((URL) -> URL)? = defaultOnSuccess, onFailure: ((String) -> Void)? = defaultOnFailure) -> URL? {
    let fileManager = FileManager.default

    if fileManager.fileExists(atPath: url.path) {
        return onSuccess?(url)
    } else {
        onFailure?("File does not exist at path: \(url.path)")
        return nil
    }
}

func checkFileNonEmpty(at url: URL, onSuccess: ((URL) -> URL)? = defaultOnSuccess, onFailure: ((String) -> Void)? = defaultOnFailure) -> URL? {
    let fileManager = FileManager.default

    do {
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        if let fileSize = attributes[FileAttributeKey.size] as? NSNumber, fileSize.intValue > 0 {
            return onSuccess?(url)
        } else {
            onFailure?("File is empty at path: \(url.path)")
            return nil
        }
    } catch {
        onFailure?("Failed to get file attributes at path: \(url.path), error: \(error.localizedDescription)")
        return nil
    }
}

func checkFileExistAndNonEmpty(at url: URL, onSuccess: ((URL) -> URL)? = defaultOnSuccess, onFailure: ((String) -> Void)? = defaultOnFailure) -> URL? {
    guard let existingURL = checkFileExist(at: url, onSuccess: onSuccess, onFailure: onFailure) else {
        return nil
    }
    guard let nonEmptyURL = checkFileNonEmpty(at: existingURL, onSuccess: onSuccess, onFailure: onFailure) else {
        return nil
    }

    return nonEmptyURL
}

func removeExistingFile(at url: URL, onSuccess: ((URL) -> URL)? = defaultOnSuccess, onFailure: ((String) -> Void)? = defaultOnFailure) -> URL? {
    guard let fileURL = checkFileExist(at: url, onSuccess: onSuccess, onFailure: onFailure) else {
        return nil
    }

    do {
        try FileManager.default.removeItem(at: url)
        print("Removed existing file: \(url)")
        return onSuccess?(url)
    } catch {
        print("Error removing file: \(error.localizedDescription)")
        return nil
    }
}
