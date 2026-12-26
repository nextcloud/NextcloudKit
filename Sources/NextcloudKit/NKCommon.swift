// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2019 Marino Faggiana
// SPDX-FileCopyrightText: 2023 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Alamofire

public enum NKTypeReachability: Int, Sendable {
    case unknown = 0
    case notReachable = 1
    case reachableEthernetOrWiFi = 2
    case reachableCellular = 3
}

public protocol NextcloudKitDelegate: AnyObject, Sendable {
    func authenticationChallenge(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @Sendable @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void)
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession)

    func networkReachabilityObserver(_ typeReachability: NKTypeReachability)

    func request<Value>(_ request: DataRequest, didParseResponse response: AFDataResponse<Value>)

    func downloadProgress(_ progress: Float, totalBytes: Int64, totalBytesExpected: Int64, fileName: String, serverUrl: String, session: URLSession, task: URLSessionTask)
    func uploadProgress(_ progress: Float, totalBytes: Int64, totalBytesExpected: Int64, fileName: String, serverUrl: String, session: URLSession, task: URLSessionTask)

    func downloadingFinish(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL)

    func downloadComplete(fileName: String, serverUrl: String, allHeaderFields: [AnyHashable : Any]?, task: URLSessionTask, error: NKError)
    func uploadComplete(fileName: String, serverUrl: String, allHeaderFields: [AnyHashable : Any]?, task: URLSessionTask, error: NKError)
}

public extension NextcloudKitDelegate {
    func authenticationChallenge(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @Sendable @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(.performDefaultHandling, nil)
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) { }

    func networkReachabilityObserver(_ typeReachability: NKTypeReachability) { }

    func request<Value>(_ request: DataRequest, didParseResponse response: AFDataResponse<Value>) { }

    func downloadProgress(_ progress: Float, totalBytes: Int64, totalBytesExpected: Int64, fileName: String, serverUrl: String, session: URLSession, task: URLSessionTask) { }
    func uploadProgress(_ progress: Float, totalBytes: Int64, totalBytesExpected: Int64, fileName: String, serverUrl: String, session: URLSession, task: URLSessionTask) { }

    func downloadingFinish(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) { }

    func downloadComplete(fileName: String, serverUrl: String, allHeaderFields: [AnyHashable : Any]?, task: URLSessionTask, error: NKError) { }
    func uploadComplete(fileName: String, serverUrl: String, allHeaderFields: [AnyHashable : Any]?, task: URLSessionTask, error: NKError) { }
}

public struct NKCommon: Sendable {
    public var nksessions = SynchronizedNKSessionArray()
    public var delegate: NextcloudKitDelegate?
    public var groupIdentifier: String?
    public let typeIdentifiers: NKTypeIdentifiers = .shared

    #if os(iOS) || os(visionOS)
    /// Shared by every copy, so sessions created before the store was set see it too.
    let clientIdentityStoreBox = NKClientIdentityStoreBox()

    /// Answers the client certificate challenges of all sessions when set; see ``NKClientIdentityStore``.
    public var clientIdentityStore: NKClientIdentityStore? {
        clientIdentityStoreBox.store
    }
    #endif

    // Roor fileName folder
    public let rootFileName: String = ".__NC_ROOT__"

    // Foreground
    public let identifierSessionDownload: String = "com.nextcloud.nextcloudkit.session.download"
    public let identifierSessionUpload: String = "com.nextcloud.nextcloudkit.session.upload"
    // Background
    public let identifierSessionDownloadBackground: String = "com.nextcloud.session.downloadbackground"
    public let identifierSessionDownloadBackgroundExt: String = "com.nextcloud.session.downloadextension"

    public let identifierSessionUploadBackground: String = "com.nextcloud.session.uploadbackground"
    public let identifierSessionUploadBackgroundWWan: String = "com.nextcloud.session.uploadbackgroundWWan"
    public let identifierSessionUploadBackgroundExt: String = "com.nextcloud.session.uploadextension"

    public let rootQueue = DispatchQueue(label: "com.nextcloud.session.rootQueue")
    public let requestQueue = DispatchQueue(label: "com.nextcloud.session.requestQueue")
    public let serializationQueue = DispatchQueue(label: "com.nextcloud.session.serializationQueue")
    public let responseQueue = DispatchQueue(label: "com.nextcloud.nextcloudkit.responsequeue", qos: .userInitiated, attributes: .concurrent)

    @available(*, deprecated, renamed: "responseQueue")
    public var backgroundQueue: DispatchQueue { responseQueue }
    private let logQueue = DispatchQueue(label: "com.nextcloud.nextcloudkit.queuelog", attributes: .concurrent )

    public let headerAccount = "X-NC-Account"
    public let headerCheckInterceptor = "X-NC-CheckInterceptor"
    public let groupDefaultsUnauthorized = "Unauthorized"
    public let groupDefaultsUnavailable = "Unavailable"
    public let groupDefaultsToS = "ToS"

    // MARK: - Init

    init() { }

    // MARK: - Chunked File

    /// Async chunking version that mirrors the original callback-based API,
    /// but returns the result and throws `NKError` with the same domain/codes.
    /// - Error domain: "chunkedFile"
    ///   - -1: Failed to open/read input
    ///   - -2: Failed to create output directory / open chunk file
    ///   - -3: Not enough disk space
    ///   - -4: Write error
    ///   - -5: Cancelled
    public func chunkedFile(inputDirectory: String,
                            outputDirectory: String,
                            fileName: String,
                            chunkSize: Int,
                            filesChunk: [(fileName: String, size: Int64)],
                            chunkProgressHandler: @escaping (_ total: Int, _ counter: Int) -> Void = { _, _ in }) async throws -> [(fileName: String, size: Int64)] {
        // If caller already has chunk list, recompute incremental sizes from disk and return.
        if !filesChunk.isEmpty {
            var recomputed: [(fileName: String, size: Int64)] = []
            var running: Int64 = 0
            for item in filesChunk {
                try Task.checkCancellation()
                let path = outputDirectory + "/" + item.fileName
                let sz = getFileSize(filePath: path)
                running += sz
                recomputed.append((fileName: item.fileName, size: running))
            }
            return recomputed
        }

        try Task.checkCancellation()

        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        var reader: FileHandle?
        var writer: FileHandle?
        var chunkWrittenBytes = 0
        var counter = 1
        var incrementalSize: Int64 = 0
        var resultChunks: [(fileName: String, size: Int64)] = []
        var dynamicChunkSize = chunkSize
        let bufferSize = 1_000_000

        // Compute total size and planned chunk count (with edge-case inflation)
        let inputFilePath = inputDirectory + "/" + fileName
        let totalSize = getFileSize(filePath: inputFilePath)
        var plannedCount: Int = totalSize > 0 ? Int(totalSize / Int64(chunkSize)) : 0

        if plannedCount > 10_000 {
            dynamicChunkSize += 100_000_000 // add 100 MB to reduce the chunk count in extreme cases
            plannedCount = totalSize > 0 ? Int(totalSize / Int64(dynamicChunkSize)) : 0
        }

        // Ensure output directory exists
        if !fileManager.fileExists(atPath: outputDirectory, isDirectory: &isDirectory) {
            do {
                try fileManager.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true, attributes: nil)
            } catch {
                throw NKError(errorCode: -2, errorDescription: "Failed to create the output directory for file chunks.")
            }
        }

        // Open input file
        do {
            reader = try .init(forReadingFrom: URL(fileURLWithPath: inputFilePath))
        } catch {
            throw NKError(errorCode: -1, errorDescription: "Failed to open the input file for reading.")
        }

        defer {
            // Always close I/O
            try? writer?.close()
            try? reader?.close()
        }

        // Helper: cooperative cancellation mapped to same error code
        @inline(__always)
        func checkCancelled() throws {
            if Task.isCancelled {
                throw NKError(errorCode: -5, errorDescription: "Chunking was cancelled.", kind: .cancelled)
            }
        }

        // Main loop
        outerLoop: repeat {
            // Periodically honor cancellation
            try checkCancelled()

            let result = autoreleasepool(invoking: { () -> Int in
                // Extra cancellation points inside the pool
                if Task.isCancelled {
                    return -5
                }

                let remaining = chunkSize - chunkWrittenBytes
                guard let rawBuffer = reader?.readData(ofLength: min(bufferSize, remaining)) else {
                    return -1 // read failed
                }

                // EOF
                if rawBuffer.isEmpty {
                    if writer != nil {
                        writer?.closeFile()
                        writer = nil
                        chunkProgressHandler(plannedCount, counter)
                        counter += 1
                    }
                    return 0
                }

                let safeBuffer = Data(rawBuffer)

                if Task.isCancelled {
                    return -5
                }

                // Open next chunk lazily
                if writer == nil {
                    let fileNameChunk = String(counter)
                    let outputFileName = outputDirectory + "/" + fileNameChunk
                    fileManager.createFile(atPath: outputFileName, contents: nil, attributes: nil)
                    do {
                        writer = try FileHandle(forWritingTo: URL(fileURLWithPath: outputFileName))
                    } catch {
                        return -2 // cannot open writer
                    }
                    resultChunks.append((fileName: fileNameChunk, size: 0))
                }

                // Check free disk space (best-effort)
                if let free = try? URL(fileURLWithPath: outputDirectory)
                    .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                    .volumeAvailableCapacityForImportantUsage,
                   free < Int64(safeBuffer.count * 2) {
                    return -3 // not enough disk space
                }

                do {
                    try writer?.write(contentsOf: safeBuffer)
                    chunkWrittenBytes += safeBuffer.count

                    if chunkWrittenBytes >= chunkSize {
                        writer?.closeFile()
                        writer = nil
                        chunkWrittenBytes = 0
                        chunkProgressHandler(plannedCount, counter)
                        counter += 1
                    }
                    return 1 // OK
                } catch {
                    return -4 // write error
                }
            })

            switch result {
            case 0:
                break outerLoop
            case 1:
                continue
            case -1:
                throw NKError(errorCode: -1, errorDescription: "Failed to read data from the input file.")
            case -2:
                throw NKError(errorCode: -2, errorDescription: "Failed to open the output chunk file for writing.")
            case -3:
                throw NKError(errorCode: -3, errorDescription: "There is not enough available disk space to proceed.", kind: .localStorageFull)
            case -4:
                throw NKError(errorCode: -4, errorDescription: "Failed to write data to chunk file.")
            case -5:
                throw NKError(errorCode: -5, errorDescription: "Chunking was cancelled.", kind: .cancelled)
            default:
                continue
            }
        } while true

        // Recompute incremental sizes from disk
        for i in 0..<resultChunks.count {
            try checkCancelled()
            let path = outputDirectory + "/" + resultChunks[i].fileName
            let size = getFileSize(filePath: path)
            incrementalSize += size
            resultChunks[i].size = incrementalSize
        }

        try checkCancelled()
        return resultChunks
    }

    // MARK: - Server Error GroupDefaults

    public func appendServerErrorAccount(_ account: String, errorCode: Int) async {
        guard let groupDefaults = UserDefaults(suiteName: groupIdentifier) else {
            return
        }
        let capabilities = await NKCapabilities.shared.getCapabilities(for: account)

        /// Unavailable
        if errorCode == 503 {
            var array = groupDefaults.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnavailable) as? [String] ?? []

            if !array.contains(account) {
                array.append(account)
                groupDefaults.set(array, forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnavailable)
            }
        /// Unauthorized
        } else if errorCode == 401 {
            var array = groupDefaults.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnauthorized) as? [String] ?? []

            if !array.contains(account) {
                array.append(account)
                groupDefaults.set(array, forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsUnauthorized)
            }
        /// ToS
        } else if errorCode == 403, capabilities.termsOfService {
            var array = groupDefaults.array(forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsToS) as? [String] ?? []

            if !array.contains(account) {
                array.append(account)
                groupDefaults.set(array, forKey: NextcloudKit.shared.nkCommonInstance.groupDefaultsToS)
            }
        }
    }

    // MARK: - Common

    public func getSessionConfigurationIdentifier(_ identifier: String, account: String) -> String {
        return "\(identifier).\(account)"
    }

    public func getStandardHeaders(account: String,
                                   options: NKRequestOptions? = nil,
                                   contentType: String? = nil,
                                   accept: String? = nil,
                                   password: String? = nil) -> HTTPHeaders? {
        guard let session = nksessions.session(forAccount: account) else {
            return nil
        }
        var headers: HTTPHeaders = []
        let authPassword: String

        if let password, !password.isEmpty {
            authPassword = password
        } else {
            authPassword = session.password
        }

        headers.update(.authorization(username: session.user, password: authPassword))

        headers.update(.userAgent(session.userAgent))
        if let customUserAgent = options?.customUserAgent {
            headers.update(.userAgent(customUserAgent))
        }
        if let contentType {
            headers.update(.contentType(contentType))
        }
        if let accept {
            headers.update(name: "Accept", value: accept)
        } else {
            headers.update(name: "Accept", value: "application/json")
        }
        headers.update(name: "OCS-APIRequest", value: "true")
        for (key, value) in options?.customHeader ?? [:] {
            headers.update(name: key, value: value)
        }
        headers.update(name: headerAccount, value: account)
        if let checkInterceptor = options?.checkInterceptor {
            headers.update(name: headerCheckInterceptor, value: checkInterceptor.description)
        }
        // Paginate
        if let options {
            if options.paginate {
                headers.update(name: "X-NC-Paginate", value: "true")
            }
            if let paginateCount = options.paginateCount {
                headers.update(name: "X-NC-Paginate-Count", value: "\(paginateCount)")
            }
            if let paginateOffset = options.paginateOffset {
                headers.update(name: "X-NC-Paginate-Offset", value: "\(paginateOffset)")
            }
            if let paginateToken = options.paginateToken {
                headers.update(name: "X-NC-Paginate-Token", value: paginateToken)
            }
        }
        return headers
    }

    public func createStandardUrl(serverUrl: String, endpoint: String) -> URLConvertible? {
        guard var serverUrl = serverUrl.urlEncoded else { return nil }

        if serverUrl.last != "/" { serverUrl = serverUrl + "/" }
        serverUrl = serverUrl + endpoint
        return serverUrl.asUrl
    }

    public func findHeader(_ header: String, allHeaderFields: [AnyHashable: Any]?) -> String? {
        guard let allHeaderFields = allHeaderFields else { return nil }
        let keyValues = allHeaderFields.map { (String(describing: $0.key).lowercased(), String(describing: $0.value)) }

        if let headerValue = keyValues.filter({ $0.0 == header.lowercased() }).first {
            return headerValue.1
        }
        return nil
    }

    /// Normalizes an HTTP ETag value by removing wrapping quotes when present.
    /// - Parameter value: The raw ETag header value returned by the HTTP response.
    /// - Returns: The normalized ETag value without surrounding double quotes.
    public func normalizedETag(_ value: String?) -> String? {
        guard let value else {
            return nil
        }

        return value.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    func getHostName(urlString: String) -> String? {
        guard let url = URLComponents(string: urlString),
              let scheme = url.scheme,
              let host = url.host,
              !host.isEmpty else { return nil }

        var origin = URLComponents()
        origin.scheme = scheme
        origin.host = host
        origin.port = url.port
        return origin.string
    }

    func getHostNameComponent(urlString: String) -> String? {
        if let url = URL(string: urlString) {
            let components = url.pathComponents
            return components.joined(separator: "")
        }
        return nil
    }

    func getFileSize(filePath: String) -> Int64 {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: filePath)
            return attributes[FileAttributeKey.size] as? Int64 ?? 0
        } catch {
            debugPrint(error)
        }
        return 0
    }

    public func getSessionErrorFromAFError(_ afError: AFError?) -> NSError? {
        if let afError = afError?.asAFError {
            switch afError {
            case .sessionTaskFailed(let sessionError):
                return sessionError as NSError
            default: break
            }
        }
        return nil
    }
 }
