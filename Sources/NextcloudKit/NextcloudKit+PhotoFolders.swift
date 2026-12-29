// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Alamofire

public extension NextcloudKit {
    /// Lists a folder the way the Folders and Shared with you views of the Photos app do: its
    /// subfolders that hold photos or videos, and the photos and videos it contains. Needs the
    /// Photos app on the server.
    ///
    /// - Parameters:
    ///   - path: The folder, relative to the account's root, for example `/` or `/Photos/Trip`.
    ///   - shared: `false` lists only the account's own files (Folders); `true` lists only what
    ///     other users shared with the account (Shared with you).
    ///   - account: The account performing the request.
    ///   - options: Optional request options.
    ///   - taskHandler: Callback for the underlying URL session task.
    /// - Returns: The folder's content, without the folder itself; folders first, as the server
    ///   sends them. `nil` on failure; a missing folder fails with HTTP 404.
    func getPhotoFolder(path: String,
                        shared: Bool = false,
                        account: String,
                        options: NKRequestOptions = NKRequestOptions(),
                        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (
        account: String,
        items: [NKPhotoFolderItem]?,
        responseData: AFDataResponse<Data>?,
        error: NKError
    ) {
        let allowedCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let components = path.split(separator: "/").map(String.init)
        let encoded = components.compactMap { $0.addingPercentEncoding(withAllowedCharacters: allowedCharacters) }
        guard encoded.count == components.count,
              let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let url = nkCommonInstance.createStandardUrl(serverUrl: nkSession.urlBase,
                                                          endpoint: "index.php/apps/photos/api/v1/" + (shared ? "shared/" : "albums/") + encoded.joined(separator: "/")),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options, accept: "application/json") else {
            return (account, nil, nil, .urlError)
        }

        let response = await nkSession.sessionData.request(url, method: .get, headers: headers, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance))
            .validate(statusCode: 200..<300)
            .onURLSessionTaskCreation { task in
                task.taskDescription = options.taskDescription
                taskHandler(task)
            }
            .serializingData()
            .response
        switch response.result {
        case .failure(let error):
            return (account, nil, response, NKError(error: error, afResponse: response, responseData: response.data))
        case .success(let data):
            guard let items = NKPhotoFolderItem.items(from: data) else {
                return (account, nil, response, .invalidData)
            }
            let folderPath = "/" + components.joined(separator: "/")
            return (account, items.filter { $0.path != folderPath }, response, .success)
        }
    }
}
