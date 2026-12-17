// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Dhanesh
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Alamofire
import SwiftyJSON
import SwiftyXMLParser

public extension NextcloudKit {

    // MARK: - Album

    /// Lists the albums of `collection`: the account's own albums, or the albums shared with it.
    func fetchAllAlbums(
        for account: String,
        collection: NKPhotoAlbumCollection = .albums,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
        completion: @escaping (Result<[NKPhotoAlbum], NKError>) -> Void) {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let endpoint = albumEndpoint(userId: nkSession.userId, collection: collection),
              let url = nkCommonInstance.createStandardUrl(
                serverUrl: nkSession.urlBase,
                endpoint: endpoint
              ),
              let collectionURL = try? url.asURL(),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }
        let propfindXML = """
        <?xml version="1.0"?>
        <d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns" xmlns:ocs="http://open-collaboration-services.org/ns">
            <d:prop>
                <nc:last-photo />
                <nc:nbItems />
                <nc:location />
                <nc:dateRange />
                <nc:collaborators />
                <nc:original-name />
            </d:prop>
        </d:propfind>
        """
        var urlRequest: URLRequest

        do {
            try urlRequest = URLRequest(url: url, method: HTTPMethod(rawValue: "PROPFIND"), headers: headers)
            urlRequest.httpBody = propfindXML.data(using: .utf8)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.responseData(queue: self.nkCommonInstance.responseQueue) { response in
            switch response.result {
            case .failure(let error):
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }
            case .success:
                guard let data = response.data else {
                    return options.queue.async { completion(.failure(NKError.invalidData)) }
                }
                let albums = self.parseAlbumsXML(account: account, data: data, collectionURL: collectionURL)
                options.queue.async { completion(.success(albums)) }
            }
        }
    }

    func createNewAlbum(
        for account: String,
        albumName: String,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
        completion: @escaping (Result<String, NKError>) -> Void) {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let endpoint = albumEndpoint(userId: nkSession.userId, albumName: albumName),
              let url = nkCommonInstance.createStandardUrl(
                serverUrl: nkSession.urlBase,
                endpoint: endpoint
              ),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }
        var urlRequest: URLRequest

        do {
            try urlRequest = URLRequest(url: url, method: HTTPMethod(rawValue: "MKCOL"), headers: headers)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.response(queue: self.nkCommonInstance.responseQueue) { response in
            if let error = response.error {
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }
            } else {
                options.queue.async { completion(.success(account)) }
            }
        }
    }

    func renameAlbum(
        account: String,
        from name: String,
        to newName: String,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
        completion: @escaping (Result<String, NKError>) -> Void) {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let endpoint = albumEndpoint(userId: nkSession.userId, albumName: name),
              let url = nkCommonInstance.createStandardUrl(
                serverUrl: nkSession.urlBase,
                endpoint: endpoint
              ),
              var headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }
        guard let destinationEndpoint = albumEndpoint(userId: nkSession.userId, albumName: newName),
              let destinationUrl = nkCommonInstance.createStandardUrl(serverUrl: nkSession.urlBase, endpoint: destinationEndpoint),
              let destination = try? destinationUrl.asURL() else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }

        // Add the required MOVE header
        headers.add(name: "Destination", value: destination.absoluteString)
        // Disallow overwriting an existing destination to avoid silent data loss
        headers.add(name: "Overwrite", value: "F")

        var urlRequest: URLRequest
        do {
            try urlRequest = URLRequest(url: url, method: .init(rawValue: "MOVE"), headers: headers)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.response(queue: self.nkCommonInstance.responseQueue) { response in
            if let error = response.error {
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }
            } else {
                options.queue.async { completion(.success(account)) }
            }
        }
    }

    /// Deletes an album the account owns. For a shared album, removes it from the account only:
    /// the owner and the other collaborators keep it.
    func deleteAlbum(
        albumName: String,
        account: String,
        collection: NKPhotoAlbumCollection = .albums,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
        completion: @escaping (Result<String, NKError>) -> Void) {

        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let endpoint = albumEndpoint(userId: nkSession.userId, collection: collection, albumName: albumName),
              let url = nkCommonInstance.createStandardUrl(
                serverUrl: nkSession.urlBase,
                endpoint: endpoint
              ),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }

        var urlRequest: URLRequest
        do {
            try urlRequest = URLRequest(url: url, method: .delete, headers: headers)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.response(queue: self.nkCommonInstance.responseQueue) { response in
            if let error = response.error {
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }
            } else {
                options.queue.async { completion(.success(account)) }
            }
        }
    }

    // MARK: - Album Collaborators

    /// Replaces the users, groups and public links an album the account owns is shared with.
    ///
    /// Pass the whole list: collaborators that are not in it are removed. To create a public link,
    /// add `NKPhotoAlbumCollaborator.newPublicLink()`; the server generates its token, which the
    /// next `fetchAllAlbums` returns. Only the owner can change the collaborators of an album.
    func updateAlbumCollaborators(
        albumName: String,
        collaborators: [NKPhotoAlbumCollaborator],
        account: String,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
        completion: @escaping (Result<String, NKError>) -> Void) {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let endpoint = albumEndpoint(userId: nkSession.userId, albumName: albumName),
              let url = nkCommonInstance.createStandardUrl(
                serverUrl: nkSession.urlBase,
                endpoint: endpoint
              ),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options, contentType: "application/xml", accept: "application/xml") else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }
        guard let body = albumCollaboratorsRequestBody(collaborators) else {
            return options.queue.async { completion(.failure(NKError.invalidData)) }
        }
        var urlRequest: URLRequest

        do {
            try urlRequest = URLRequest(url: url, method: HTTPMethod(rawValue: "PROPPATCH"), headers: headers)
            urlRequest.httpBody = body.data(using: .utf8)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.responseData(queue: self.nkCommonInstance.responseQueue) { response in
            switch response.result {
            case .failure(let error):
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }
            case .success(let data):
                // A 207 response reports each property on its own: the change can still be refused.
                let statuses = XML.parse(data)["d:multistatus", "d:response", "d:propstat", "d:status"].compactMap { $0.text }
                if statuses.contains(where: { !$0.contains(" 2") }) {
                    options.queue.async { completion(.failure(NKError(statusCode: 403, fallbackDescription: "The album collaborators were not changed"))) }
                } else {
                    options.queue.async { completion(.success(account)) }
                }
            }
        }
    }

    /// Async version of `updateAlbumCollaborators`: replaces the collaborators of an album the account owns.
    /// Throws the `NKError` of a failed request.
    func updateAlbumCollaboratorsAsync(
        albumName: String,
        collaborators: [NKPhotoAlbumCollaborator],
        account: String,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async throws {
        try await withCheckedThrowingContinuation { continuation in
            updateAlbumCollaborators(
                albumName: albumName,
                collaborators: collaborators,
                account: account,
                options: options,
                taskHandler: taskHandler
            ) { result in
                switch result {
                case .success:
                    continuation.resume()
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Album Photo

    /// Lists the photos and videos of an album in `collection`: one of the account's albums,
    /// an album shared with it, or a place. Their DAV paths point into the album, not to the original files.
    func fetchAlbumPhotos(
        for album: String,
        account: String,
        collection: NKPhotoAlbumCollection = .albums,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
        completion: @escaping (Result<[NKFile], NKError>) -> Void) {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let endpoint = albumEndpoint(userId: nkSession.userId, collection: collection, albumName: album),
              let url = nkCommonInstance.createStandardUrl(
                serverUrl: nkSession.urlBase,
                endpoint: endpoint
              ),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options, contentType: "application/xml", accept: "application/xml") else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }
        var urlRequest: URLRequest

        do {
            try urlRequest = URLRequest(url: url, method: HTTPMethod(rawValue: "PROPFIND"), headers: headers)
            urlRequest.httpBody = NKDataFileXML(nkCommonInstance: self.nkCommonInstance).getRequestBodyFile(
                createProperties: options.createProperties,
                removeProperties: options.removeProperties + [.lockToken]
            ).data(using: .utf8)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.responseData(queue: self.nkCommonInstance.responseQueue) { response in
            switch response.result {
            case .failure(let error):
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }

            case .success:
                guard let data = response.data else {
                    return options.queue.async { completion(.failure(NKError.invalidData)) }
                }
                Task {
                    let files = await NKDataFileXML(nkCommonInstance: self.nkCommonInstance).convertDataFile(
                        xmlData: data,
                        nkSession: nkSession,
                        rootFileName: self.nkCommonInstance.rootFileName,
                        showHiddenFiles: true,
                        includeHiddenFiles: [],
                        requestURL: response.response?.url ?? response.request?.url
                    )
                    options.queue.async { completion(.success(files)) }
                }
            }
        }
    }

    func copyPhotoToAlbum(
        account: String,
        sourcePath: String,
        albumName: String,
        fileName: String,
        collection: NKPhotoAlbumCollection = .albums,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
        completion: @escaping (Result<String, NKError>) -> Void) {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              var headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }
        guard let destinationEndpoint = albumEndpoint(userId: nkSession.userId, collection: collection, albumName: albumName, fileName: fileName),
              let destinationUrl = nkCommonInstance.createStandardUrl(serverUrl: nkSession.urlBase, endpoint: destinationEndpoint),
              let destination = try? destinationUrl.asURL() else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }
        guard let sourceUrl = albumPhotoSourceURL(sourcePath: sourcePath, serverUrl: nkSession.urlBase) else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }

        headers.add(
            name: "Destination",
            value: destination.absoluteString
        )

        var urlRequest: URLRequest
        do {
            try urlRequest = URLRequest(url: sourceUrl, method: .init(rawValue: "COPY"), headers: headers)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.response(queue: self.nkCommonInstance.responseQueue) { response in
            if let error = response.error {
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }
            } else {
                options.queue.async { completion(.success(account)) }
            }
        }
    }

    func deletePhotoFromAlbum(albumName: String,
                              fileName: String,
                              account: String,
                              collection: NKPhotoAlbumCollection = .albums,
                              options: NKRequestOptions = NKRequestOptions(),
                              taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in },
                              completion: @escaping (Result<String, NKError>) -> Void) {
        // An empty file name would target the album itself with DELETE.
        guard !fileName.isEmpty else {
            return options.queue.async { completion(.failure(NKError.invalidData)) }
        }

        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let endpoint = albumEndpoint(userId: nkSession.userId, collection: collection, albumName: albumName, fileName: fileName),
              let url = nkCommonInstance.createStandardUrl(
                serverUrl: nkSession.urlBase,
                endpoint: endpoint
              ),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options) else {
            return options.queue.async { completion(.failure(NKError.urlError)) }
        }

        var urlRequest: URLRequest
        do {
            try urlRequest = URLRequest(url: url, method: .delete, headers: headers)
            urlRequest.timeoutInterval = options.timeout
        } catch {
            return options.queue.async { completion(.failure(NKError(error: error))) }
        }

        nkSession.sessionData.request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance)).validate(statusCode: 200..<300).onURLSessionTaskCreation { task in
            task.taskDescription = options.taskDescription
            taskHandler(task)
        }.response(queue: self.nkCommonInstance.responseQueue) { response in
            if let error = response.error {
                let error = NKError(error: error, afResponse: response, responseData: response.data)
                options.queue.async { completion(.failure(error)) }
            } else {
                options.queue.async { completion(.success(account)) }
            }
        }
    }

    func deletePhotoFromAlbumAsync(
        albumName: String,
        fileName: String,
        account: String,
        collection: NKPhotoAlbumCollection = .albums,
        options: NKRequestOptions = NKRequestOptions(),
        taskHandler: @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async throws {
        try await withCheckedThrowingContinuation { continuation in
            deletePhotoFromAlbum(
                albumName: albumName,
                fileName: fileName,
                account: account,
                collection: collection,
                options: options,
                taskHandler: taskHandler
            ) { result in
                switch result {
                case .success:
                    continuation.resume()

                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Helper

    // Encode each raw path component once, including literal percent signs and slashes.
    internal func albumEndpoint(userId: String,
                                collection: NKPhotoAlbumCollection = .albums,
                                albumName: String? = nil,
                                fileName: String? = nil) -> String? {
        let allowedCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var components = ["remote.php", "dav", "photos", userId, collection.rawValue]
        if let albumName { components.append(albumName) }
        if let fileName { components.append(fileName) }

        var encodedComponents: [String] = []
        for component in components {
            guard let encoded = component.addingPercentEncoding(withAllowedCharacters: allowedCharacters) else { return nil }
            encodedComponents.append(encoded)
        }
        return encodedComponents.joined(separator: "/") + (fileName == nil ? "/" : "")
    }

    // Resolve root-relative DAV paths against the origin, and relative paths against the installation.
    internal func albumPhotoSourceURL(sourcePath: String, serverUrl: String) -> URL? {
        guard let encodedSource = sourcePath.urlEncoded,
              let encodedBase = serverUrl.urlEncoded,
              let baseURL = URL(string: encodedBase.hasSuffix("/") ? encodedBase : encodedBase + "/"),
              let sourceURL = URL(string: encodedSource, relativeTo: baseURL)?.absoluteURL,
              let scheme = sourceURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return sourceURL
    }

    internal func parseAlbumsXML(account: String, data: Data, collectionURL: URL) -> [NKPhotoAlbum] {
        let xml = XML.parse(data)
        var albums: [NKPhotoAlbum] = []
        let elements = xml["d:multistatus", "d:response"]

        for element in elements {
            let href = element["d:href"].element?.text ?? ""
            // PROPFIND also returns the requested collection, which is not an album.
            guard !href.isEmpty,
                  let resourceURL = URL(string: href, relativeTo: collectionURL),
                  resourceURL.pathComponents != collectionURL.pathComponents else {
                continue
            }
            // Properties the server lacks come in a second propstat with status 404: read the 200 one.
            guard let propstat = element["d:propstat"].first(where: { ($0["d:status"].element?.text ?? "").contains("200") }) else {
                continue
            }
            let prop = propstat["d:prop"]
            let lastPhoto = prop["nc:last-photo"].element?.text
            let nbItems = prop["nc:nbItems"].element?.text.flatMap { Int($0) }
            let location = prop["nc:location"].element?.text
            let dateRange = prop["nc:dateRange"].element?.text
            let collaborators = prop["nc:collaborators"].element?.text
            let collaboratorList = parseAlbumCollaborators(prop["nc:collaborators"]["nc:collaborator"])
            let originalName = prop["nc:original-name"].element?.text

            albums.append(NKPhotoAlbum(
                account: account,
                href: href,
                lastPhotoId: lastPhoto,
                itemCount: nbItems,
                location: location,
                dateRange: dateRange,
                collaborators: collaborators,
                collaboratorList: collaboratorList,
                originalName: originalName
            ))
        }

        return albums
    }

    // Entries of an unknown kind are skipped: saving the list back would fail on them.
    internal func parseAlbumCollaborators(_ elements: XML.Accessor) -> [NKPhotoAlbumCollaborator] {
        var collaborators: [NKPhotoAlbumCollaborator] = []
        for element in elements {
            guard let id = element["id"].element?.text,
                  let rawKind = element["type"].element?.text.flatMap({ Int($0) }),
                  let kind = NKPhotoAlbumCollaborator.Kind(rawValue: rawKind) else {
                continue
            }
            collaborators.append(NKPhotoAlbumCollaborator(id: id, label: element["label"].element?.text ?? id, kind: kind))
        }
        return collaborators
    }

    // The server reads `nc:collaborators` as a JSON array of `{id, label, type}`.
    internal func albumCollaboratorsRequestBody(_ collaborators: [NKPhotoAlbumCollaborator]) -> String? {
        let entries = collaborators.map { ["id": $0.id, "label": $0.label, "type": $0.kind.rawValue] as [String: Any] }
        guard let data = try? JSONSerialization.data(withJSONObject: entries),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        let escaped = json
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        return """
        <?xml version="1.0"?>
        <d:propertyupdate xmlns:d="DAV:" xmlns:nc="http://nextcloud.org/ns">
            <d:set>
                <d:prop>
                    <nc:collaborators>\(escaped)</nc:collaborators>
                </d:prop>
            </d:set>
        </d:propertyupdate>
        """
    }
}
