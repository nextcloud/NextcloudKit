// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2020 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Foundation
import Alamofire

private func installDownloadedFile(from source: URL, to destination: URL) throws {
    try source.withUnsafeFileSystemRepresentation { sourcePath in
        try destination.withUnsafeFileSystemRepresentation { destinationPath in
            guard let sourcePath, let destinationPath else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            // Staging beside the destination allows rename to replace it atomically.
            guard rename(sourcePath, destinationPath) == 0 else {
                let errorCode = errno
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode))
            }
        }
    }
}

public extension NextcloudKit {
    /// Downloads a remote file and stores it at a local path for the specified Nextcloud account.
    /// It provides detailed progress, headers, and metadata such as ETag, last modified date, and content length.
    ///
    /// Parameters:
    /// - serverUrlFileName: A value representing the remote file URL or path (typically String or URL).
    /// - fileNameLocalPath: The local filesystem path where the file should be saved.
    /// - account: The Nextcloud account performing the download.
    /// - options: Optional request options (default is empty).
    /// - requestHandler: Closure to access the Alamofire `DownloadRequest`, which uses a temporary destination.
    /// - taskHandler: Closure to access the underlying `URLSessionTask` (e.g. for progress or cancellation).
    /// - progressHandler: Closure that receives periodic progress updates.
    /// - completionHandler: Closure returning the account, response, and NKError. On success, the response points to the installed file.
    func download(serverUrlFileName: Any,
                  fileNameLocalPath: String,
                  account: String,
                  options: NKRequestOptions = NKRequestOptions(),
                  requestHandler: @escaping (_ request: DownloadRequest) -> Void = { _ in },
                  taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
                  progressHandler: @escaping (_ progress: Progress) -> Void = { _ in },
                  completionHandler: @escaping (_ account: String, _ response: AFDownloadResponse<URL?>?, _ nKError: NKError) -> Void) {
        var convertible: URLConvertible?
        if serverUrlFileName is URL {
            convertible = serverUrlFileName as? URLConvertible
        } else if serverUrlFileName is String || serverUrlFileName is NSString {
            convertible = (serverUrlFileName as? String)?.encodedToUrl
        }
        guard let url = convertible,
              let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
            return options.queue.async { completionHandler(account, nil, .urlError) }
        }
        let destinationURL = URL(fileURLWithPath: fileNameLocalPath)
        let stagingURL = destinationURL.deletingLastPathComponent().appendingPathComponent(".nextcloud-download-\(UUID().uuidString)")
        let destination: DownloadRequest.Destination = { _, _ in
            (stagingURL, [.createIntermediateDirectories])
        }

        let request = nkSession.sessionData.download(url, method: .get, encoding: URLEncoding.default, headers: headers, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance), to: destination).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            options.queue.async { taskHandler(task) }
        } .downloadProgress { progress in
            options.queue.async { progressHandler(progress) }
        } .response(queue: self.nkCommonInstance.responseQueue) { response in
            let result = response.result.flatMap { fileURL -> Result<URL?, AFError> in
                guard let fileURL else {
                    return .failure(.responseSerializationFailed(reason: .inputFileNil))
                }
                do {
                    try installDownloadedFile(from: fileURL, to: destinationURL)
                    return .success(destinationURL)
                } catch {
                    return .failure(.downloadedFileMoveFailed(error: error, source: fileURL, destination: destinationURL))
                }
            }
            if case .failure = result {
                try? FileManager.default.removeItem(at: response.fileURL ?? stagingURL)
            }
            let completedResponse = AFDownloadResponse(
                request: response.request,
                response: response.response,
                fileURL: try? result.get(),
                resumeData: response.resumeData,
                metrics: response.metrics,
                serializationDuration: response.serializationDuration,
                result: result
            )
            let nkError = self.evaluateDownloadResponse(completedResponse)

            options.queue.async {
                completionHandler(account, completedResponse, nkError)
            }
        }

        options.queue.async { requestHandler(request) }
    }

    /// Asynchronously downloads a file to the specified local path, with optional progress and task tracking.
    /// - Parameters:
    ///   - serverUrlFileName: A URL or object convertible to a URL string.
    ///   - fileNameLocalPath: Destination path for the local file.
    ///   - account: The Nextcloud account used for the request.
    ///   - options: Optional request configuration.
    ///   - requestHandler: Handler for accessing the `DownloadRequest`, which uses a temporary destination.
    ///   - taskHandler: Handler for monitoring the `URLSessionTask`.
    ///   - progressHandler: Progress tracking callback.
    /// - Returns: The account, response, and NKError. On success, the response points to the installed file.
    func downloadAsync(serverUrlFileName: Any,
                       fileNameLocalPath: String,
                       account: String,
                       options: NKRequestOptions = NKRequestOptions(),
                       requestHandler: @escaping (_ request: DownloadRequest) -> Void = { _ in },
                       taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
                       progressHandler: @escaping (_ progress: Progress) -> Void = { _ in }
    ) async -> (
        account: String,
        response: AFDownloadResponse<URL?>?,
        nkError: NKError
    ) {
        await withCheckedContinuation { continuation in
            download(serverUrlFileName: serverUrlFileName,
                     fileNameLocalPath: fileNameLocalPath,
                     account: account,
                     options: options,
                     requestHandler: requestHandler,
                     taskHandler: taskHandler,
                     progressHandler: progressHandler) { account, response, nkError in
                continuation.resume(returning: (
                    account: account,
                    response: response,
                    nkError: nkError
                ))
            }
        }
    }
}
