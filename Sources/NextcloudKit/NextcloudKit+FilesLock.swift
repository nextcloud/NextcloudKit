// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2022 Henrik Sorch
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Alamofire
import SwiftyJSON

public extension NextcloudKit {
    ///
    /// Sends a WebDAV `LOCK` or `UNLOCK` request for a file on the server, depending on the `shouldLock` flag.
    /// Set `Lock-Token` in `options.customHeader` to release only the matching WebDAV lock.
    /// Without it, an unlock uses Nextcloud's user override.
    ///
    /// > Structured Concurrency: Use ``lockUnlockFileResult(serverUrlFileName:type:shouldLock:account:options:taskHandler:)`` for an `async` implementation which `throws`.
    ///
    /// Parameters:
    ///     - serverUrlFileName: Fully qualified and encoded URL of the file to lock/unlock.
    ///     - type: Optionally, the type of the lock as supported by the server.
    ///     - shouldLock: Pass `true` to lock the file, `false` to unlock it.
    ///     - account: The Nextcloud account performing the operation.
    ///     - options: Optional request options (e.g. headers, queue).
    ///     - taskHandler: Closure to access the URLSessionTask.
    ///     - completion: Completion handler returning the account, response, and NKError.
    ///
    func lockUnlockFile(serverUrlFileName: String,
                        type: NKLockType? = nil,
                        shouldLock: Bool,
                        account: String,
                        options: NKRequestOptions = NKRequestOptions(),
                        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
                        completion: @escaping (_ account: String, _ responseData: AFDataResponse<Data>?, _ error: NKError) -> Void) {
        Task {
            guard let url = serverUrlFileName.encodedToUrl else {
                return options.queue.async {
                    completion(account, nil, .urlError)
                }
            }

            let method = HTTPMethod(rawValue: shouldLock ? "LOCK" : "UNLOCK")

            guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
                  var headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
                return options.queue.async {
                    completion(account, nil, .urlError)
                }
            }

            if !shouldLock, headers["Lock-Token"] != nil {
                // The user override bypasses the server's token check.
                headers.remove(name: "X-User-Lock")
                headers.remove(name: "X-User-Lock-Type")
            } else {
                headers.update(name: "X-User-Lock", value: "1")
                let capabilities = await NKCapabilities.shared.getCapabilities(for: account)
                if capabilities.filesLockTypes, let type {
                    headers.update(name: "X-User-Lock-Type", value: String(type.rawValue))
                }
            }

            nkSession
                .sessionData
                .request(url, method: method, encoding: URLEncoding.default, headers: headers, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance))
                .validate(statusCode: 200..<300)
                .onURLSessionTaskCreation { task in
                task.taskDescription = options.taskDescription
                taskHandler(task)
            }.responseData(queue: self.nkCommonInstance.responseQueue) { response in
                switch response.result {
                    case .failure(let error):
                        let error = NKError(error: error, afResponse: response, responseData: response.data)

                        options.queue.async {
                            completion(account, response, error)
                        }
                    case .success:
                        options.queue.async {
                            completion(account, response, .success)
                        }
                }
            }
        }
    }

    ///
    /// Asynchronously locks or unlocks a file on the server via WebDAV.
    ///
    /// - Parameters:
    ///     - serverUrlFileName: The server-side full URL of the file to lock or unlock.
    ///     - shouldLock: `true` to lock the file, `false` to unlock it.
    ///     - account: The Nextcloud account performing the action.
    ///     - options: Optional request configuration (headers, queue, etc.).
    ///     - taskHandler: Optional monitoring of the `URLSessionTask`.
    ///
    /// - Returns: The operation result, including the resource ETag even when unlocking.
    ///
    func lockUnlockFileResult(serverUrlFileName: String, type: NKLockType? = nil, shouldLock: Bool, account: String, options: NKRequestOptions = NKRequestOptions(), taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in }) async throws -> NKLockOperationResult {
        try await withCheckedThrowingContinuation { continuation in
            lockUnlockFile(serverUrlFileName: serverUrlFileName, type: type, shouldLock: shouldLock, account: account, options: options, taskHandler: taskHandler) { _, responseData, error in
                switch error {
                    case .success:
                        guard let data = responseData?.data, !data.isEmpty else {
                            continuation.resume(returning: NKLockOperationResult())
                            return
                        }
                        continuation.resume(returning: NKLockOperationResult(data: data))
                    default:
                        continuation.resume(throwing: error)
                    }
            }
        }
    }

    ///
    /// Asynchronously locks or unlocks a file on the server via WebDAV.
    ///
    /// - Parameters:
    ///   - serverUrlFileName: The server-side full URL of the file to lock or unlock.
    ///   - shouldLock: `true` to lock the file, `false` to unlock it.
    ///   - account: The Nextcloud account performing the action.
    ///   - options: Optional request configuration (headers, queue, etc.).
    ///   - taskHandler: Optional monitoring of the `URLSessionTask`.
    ///
    /// - Returns: Lock metadata parsed from the response, or `nil` when absent or unparseable.
    ///   A `nil` value alone does not confirm that the resource is unlocked.
    ///
    func lockUnlockFile(serverUrlFileName: String, type: NKLockType? = nil, shouldLock: Bool, account: String, options: NKRequestOptions = NKRequestOptions(), taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in }) async throws -> NKLock? {
        try await lockUnlockFileResult(serverUrlFileName: serverUrlFileName,
                                       type: type,
                                       shouldLock: shouldLock,
                                       account: account,
                                       options: options,
                                       taskHandler: taskHandler).lock
    }
}
