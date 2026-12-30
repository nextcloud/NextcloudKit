// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2019 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

private func backgroundTransferLocation(for url: URL?) -> (fileName: String, serverUrl: String)? {
    guard let url,
          var parent = URLComponents(url: url.deletingLastPathComponent(), resolvingAgainstBaseURL: true) else { return nil }
    parent.query = nil
    parent.fragment = nil

    guard let serverUrl = parent.string?.removingPercentEncoding else { return nil }
    let parentWithoutTrailingSlash = serverUrl.hasSuffix("/") ? String(serverUrl.dropLast()) : serverUrl
    return (url.lastPathComponent, parentWithoutTrailingSlash)
}

public final class NKBackground: NSObject, URLSessionTaskDelegate, URLSessionDelegate, URLSessionDownloadDelegate {
    let nkCommonInstance: NKCommon

    /// The account whose client certificate comes first when this is a session's delegate; `nil` to match by host only.
    let account: String?

    public init(nkCommonInstance: NKCommon, account: String? = nil) {
        self.nkCommonInstance = nkCommonInstance
        self.account = account
        super.init()
    }

    // MARK: - Download

    /// Starts a download task for a file from the server to a local path.
    ///
    /// - Parameters:
    ///   - serverUrlFileName: The URL or URL string of the file to download.
    ///   - fileNameLocalPath: The local file path where the downloaded file will be saved.
    ///   - taskDescription: Optional description to set on the URLSession task.
    ///   - account: The Nextcloud account associated with the download.
    ///
    /// - Returns: A tuple containing:
    ///   - URLSessionDownloadTask?: The download task if created successfully.
    ///   - error: An `NKError` indicating success or failure in starting the download.
    public func download(serverUrlFileName: Any,
                         fileNameLocalPath: String,
                         taskDescription: String? = nil,
                         account: String,
                         automaticResume: Bool = true,
                         sessionIdentifier: String) -> (URLSessionDownloadTask?, error: NKError) {
        var url: URL?
        var downloadSession: URLSession?
        let groupDefaults = UserDefaults(suiteName: NextcloudKit.shared.nkCommonInstance.groupIdentifier)

        /// Check if error is in groupDefaults
        if let array = groupDefaults?.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnauthorized) as? [String],
           array.contains(account) {
            return (nil, .unauthorizedError)
        } else if let array = groupDefaults?.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnavailable) as? [String],
                  array.contains(account) {
            return (nil, .unavailableError)
        } else if let array = groupDefaults?.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsToS) as? [String],
                  array.contains(account) {
            return (nil, .forbiddenError)
        }

        if serverUrlFileName is URL {
            url = serverUrlFileName as? URL
        } else if serverUrlFileName is String || serverUrlFileName is NSString {
            url = (serverUrlFileName as? String)?.encodedToUrl as? URL
        }

        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let urlForRequest = url
        else {
            return (nil, .urlError)
        }
        var request = URLRequest(url: urlForRequest)
        let loginString = "\(nkSession.user):\(nkSession.password)"

        guard let loginData = loginString.data(using: String.Encoding.utf8)
        else {
            return (nil, .invalidData)
        }
        let base64LoginString = loginData.base64EncodedString()

        request.setValue(nkSession.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("Basic \(base64LoginString)", forHTTPHeaderField: "Authorization")

        if sessionIdentifier == nkCommonInstance.identifierSessionDownloadBackground {
            downloadSession = nkSession.sessionDownloadBackground
        } else if sessionIdentifier == nkCommonInstance.identifierSessionDownloadBackgroundExt {
            downloadSession = nkSession.sessionDownloadBackgroundExt
        }

        let task = downloadSession?.downloadTask(with: request)
        task?.taskDescription = taskDescription

        if automaticResume {
            task?.resume()
        }

        return (task, .success)
    }

    /// Asynchronously starts a download task for a file.
    ///
    /// - Parameters: Same as the synchronous version.
    ///
    /// - Returns: A tuple containing:
    ///   - downloadTask: The `URLSessionDownloadTask?` if successfully created.
    ///   - error: The `NKError` result.
    public func downloadAsync(serverUrlFileName: Any,
                              fileNameLocalPath: String,
                              taskDescription: String? = nil,
                              account: String,
                              automaticResume: Bool = true,
                              sessionIdentifier: String) async -> (
        downloadTask: URLSessionDownloadTask?,
        error: NKError
    ) {
        await withCheckedContinuation { continuation in
            let (task, error) = download(serverUrlFileName: serverUrlFileName,
                                         fileNameLocalPath: fileNameLocalPath,
                                         taskDescription: taskDescription,
                                         account: account,
                                         automaticResume: automaticResume,
                                         sessionIdentifier: sessionIdentifier)
            continuation.resume(returning: (downloadTask: task, error: error))
        }
    }

    // MARK: - Upload

    /// Starts an upload task to send a local file to the server.
    ///
    /// - Parameters:
    ///   - serverUrlFileName: The server URL or URL string where the file will be uploaded.
    ///   - fileNameLocalPath: The local file path of the file to upload.
    ///   - dateCreationFile: Optional creation date metadata for the file.
    ///   - dateModificationFile: Optional modification date metadata for the file.
    ///   - taskDescription: Optional description to set on the URLSession task.
    ///   - overwrite: Boolean indicating whether to overwrite existing files on the server.
    ///   - autoMkcol: When set to 1, instructs the server to automatically create any missing parent directories when uploading a file.
    ///   - account: The Nextcloud account associated with the upload.
    ///   - sessionIdentifier: A string identifier for the upload session.
    ///
    /// - Returns: A tuple containing:
    ///   - URLSessionUploadTask?: The upload task if created successfully.
    ///   - error: An `NKError` indicating success or failure in starting the upload.
    public func upload(serverUrlFileName: Any,
                       fileNameLocalPath: String,
                       dateCreationFile: Date?,
                       dateModificationFile: Date?,
                       taskDescription: String? = nil,
                       overwrite: Bool = false,
                       autoMkcol: Bool = false,
                       account: String,
                       automaticResume: Bool = true,
                       sessionIdentifier: String) -> (URLSessionUploadTask?, error: NKError) {
        var url: URL?
        var uploadSession: URLSession?
        let groupDefaults = UserDefaults(suiteName: NextcloudKit.shared.nkCommonInstance.groupIdentifier)

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileNameLocalPath, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return (nil, .urlError)
        }

        // A background session raises an Objective-C exception, which Swift cannot catch, when it
        // cannot read the file. A file can exist and still be unreadable, for example while the
        // device is locked, so open it once to find out and report an error instead of crashing.
        do {
            try FileHandle(forReadingFrom: URL(fileURLWithPath: fileNameLocalPath)).close()
        } catch {
            return (nil, NKError(error: error))
        }

        /// Check if error is in groupDefaults
        if let array = groupDefaults?.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnauthorized) as? [String],
           array.contains(account) {
            return (nil, .unauthorizedError)
        } else if let array = groupDefaults?.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnavailable) as? [String],
                  array.contains(account) {
            return (nil, .unavailableError)
        } else if let array = groupDefaults?.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsToS) as? [String],
                  array.contains(account) {
            return (nil, .forbiddenError)
        }

        if serverUrlFileName is URL {
            url = serverUrlFileName as? URL
        } else if serverUrlFileName is String || serverUrlFileName is NSString {
            url = (serverUrlFileName as? String)?.encodedToUrl as? URL
        }

        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let urlForRequest = url
        else {
            return (nil, .urlError)
        }

        var request = URLRequest(url: urlForRequest)
        let loginString = "\(nkSession.user):\(nkSession.password)"
        guard let loginData = loginString.data(using: String.Encoding.utf8) else {
            return (nil, .invalidData)
        }
        let base64LoginString = loginData.base64EncodedString()

        request.httpMethod = "PUT"
        request.setValue(nkSession.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("Basic \(base64LoginString)", forHTTPHeaderField: "Authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        if overwrite {
            request.setValue("true", forHTTPHeaderField: "Overwrite")
        }
        if autoMkcol {
            request.setValue("1", forHTTPHeaderField: "X-NC-WebDAV-Auto-Mkcol")
        }
        // Epoch of linux do not permitted negativ value
        if let dateCreationFile, dateCreationFile.timeIntervalSince1970 > 0 {
            request.setValue("\(dateCreationFile.timeIntervalSince1970)", forHTTPHeaderField: "X-OC-CTime")
        }
        // Epoch of linux do not permitted negativ value
        if let dateModificationFile, dateModificationFile.timeIntervalSince1970 > 0 {
            request.setValue("\(dateModificationFile.timeIntervalSince1970)", forHTTPHeaderField: "X-OC-MTime")
        }

        if sessionIdentifier == nkCommonInstance.identifierSessionUploadBackground {
            uploadSession = nkSession.sessionUploadBackground
        } else if sessionIdentifier == nkCommonInstance.identifierSessionUploadBackgroundWWan {
            uploadSession = nkSession.sessionUploadBackgroundWWan
        } else if sessionIdentifier == nkCommonInstance.identifierSessionUploadBackgroundExt {
            uploadSession = nkSession.sessionUploadBackgroundExt
        }

        let task = uploadSession?.uploadTask(with: request, fromFile: URL(fileURLWithPath: fileNameLocalPath))
        task?.taskDescription = taskDescription

        if automaticResume {
            task?.resume()
        }

        return (task, .success)
    }

    /// Asynchronously starts an upload task to send a local file.
    ///
    /// - Parameters: Same as the synchronous version.
    ///
    /// - Returns: A tuple containing:
    ///   - uploadTask: The `URLSessionUploadTask?` if successfully created.
    ///   - error: The `NKError` result.
    public func uploadAsync(serverUrlFileName: Any,
                            fileNameLocalPath: String,
                            dateCreationFile: Date?,
                            dateModificationFile: Date?,
                            taskDescription: String? = nil,
                            overwrite: Bool = false,
                            autoMkcol: Bool = false,
                            account: String,
                            automaticResume: Bool = true,
                            sessionIdentifier: String) async -> (
        uploadTask: URLSessionUploadTask?,
        error: NKError
    ) {
        await withCheckedContinuation { continuation in
            let (task, error) = upload(serverUrlFileName: serverUrlFileName,
                                       fileNameLocalPath: fileNameLocalPath,
                                       dateCreationFile: dateCreationFile,
                                       dateModificationFile: dateModificationFile,
                                       taskDescription: taskDescription,
                                       overwrite: overwrite,
                                       autoMkcol: autoMkcol,
                                       account: account,
                                       automaticResume: automaticResume,
                                       sessionIdentifier: sessionIdentifier)
            continuation.resume(returning: (uploadTask: task, error: error))
        }
    }

    // MARK: - SessionDelegate

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite != NSURLSessionTransferSizeUnknown else { return }
        guard let (fileName, serverUrl) = backgroundTransferLocation(for: downloadTask.currentRequest?.url) else { return }
        let progress = Float(totalBytesWritten) / Float(totalBytesExpectedToWrite)

        self.nkCommonInstance.delegate?.downloadProgress(progress, totalBytes: totalBytesWritten, totalBytesExpected: totalBytesExpectedToWrite, fileName: fileName, serverUrl: serverUrl, session: session, task: downloadTask)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        self.nkCommonInstance.delegate?.downloadingFinish(session, downloadTask: downloadTask, didFinishDownloadingTo: location)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend != NSURLSessionTransferSizeUnknown else { return }
        guard let (fileName, serverUrl) = backgroundTransferLocation(for: task.currentRequest?.url) else { return }
        let progress = Float(totalBytesSent) / Float(totalBytesExpectedToSend)

        self.nkCommonInstance.delegate?.uploadProgress(progress, totalBytes: totalBytesSent, totalBytesExpected: totalBytesExpectedToSend, fileName: fileName, serverUrl: serverUrl, session: session, task: task)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (fileName, serverUrl) = backgroundTransferLocation(for: task.currentRequest?.url) ?? ("", "")
        var nkError: NKError = .success

        if let response = task.response as? HTTPURLResponse {
            NKClientCertificateChallengeLog.shared.recordResponse(url: response.url, statusCode: response.statusCode)
        }

        if let response = (task.response as? HTTPURLResponse) {
            if response.statusCode >= 200 && response.statusCode < 300 {
                if let error = error {
                    nkError = NKError(error: error)
                }
            } else {
                nkError = NKError(httpResponse: response)
            }
        } else {
            if let error = error {
                nkError = NKError(error: error)
            }
        }

        if task is URLSessionDownloadTask {
            self.nkCommonInstance.delegate?.downloadComplete(fileName: fileName, serverUrl: serverUrl, allHeaderFields: (task.response as? HTTPURLResponse)?.allHeaderFields, task: task, error: nkError)
        } else if task is URLSessionUploadTask {
            self.nkCommonInstance.delegate?.uploadComplete(fileName: fileName, serverUrl: serverUrl, allHeaderFields: (task.response as? HTTPURLResponse)?.allHeaderFields, task: task, error: nkError)
        }
    }

    public func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        #if os(iOS) || os(visionOS)
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodClientCertificate,
           let store = nkCommonInstance.clientIdentityStore {
            let resolution = store.resolve(challenge, account: account)
            completionHandler(resolution.disposition, resolution.credential)
            return
        }
        #endif

        if self.nkCommonInstance.delegate == nil {
            completionHandler(URLSession.AuthChallengeDisposition.performDefaultHandling, nil)
        } else {
            self.nkCommonInstance.delegate?.authenticationChallenge(session, didReceive: challenge, completionHandler: { authChallengeDisposition, credential in
                completionHandler(authChallengeDisposition, credential)
            })
        }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        self.nkCommonInstance.delegate?.urlSessionDidFinishEvents(forBackgroundURLSession: session)
    }
}
