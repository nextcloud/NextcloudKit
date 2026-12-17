// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2019 Marino Faggiana
// SPDX-FileCopyrightText: 2023 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftyXMLParser

private func decodedDAVPathComponentMatches(_ escaped: String, _ decoded: String) -> Bool {
    escaped.removingPercentEncoding?.utf8.elementsEqual(decoded.utf8) == true
}

private func isSingleDAVPathComponent(_ name: String) -> Bool {
    // A combining mark can make a slash part of a larger Swift Character.
    !name.utf8.contains(UInt8(ascii: "/")) && name != "." && name != ".."
}

/// Decodes the last component of a DAV href into a file name.
/// A file name is a single path component: when the decoded value is not one (it contains a slash,
/// or is "." or ".."), the escaped component is returned instead.
func davFileName(fromComponent component: String) -> String {
    let decoded = component.removingPercentEncoding ?? ""
    if isSingleDAVPathComponent(decoded) {
        return decoded
    }
    // The escaped component has no slash; a literal "." or ".." is escaped as well.
    return component == "." || component == ".." ? component.replacingOccurrences(of: ".", with: "%2E") : component
}

public class NKDataFileXML: NSObject {
    var nkCommonInstance: NKCommon
    let requestBodyComments =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propfind xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:prop>
            <oc:id />
            <oc:verb />
            <oc:actorType />
            <oc:actorId />
            <oc:creationDateTime />
            <oc:objectType />
            <oc:objectId />
            <oc:isUnread />
            <oc:message />
            <oc:actorDisplayName />"
        </d:prop>
    </d:propfind>
    """

    let requestBodyCommentsMarkAsRead =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propertyupdate xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:set>
            <d:prop>
                <readMarker xmlns=\"http://owncloud.org/ns\"/>
            </d:prop>
        </d:set>
    </d:propertyupdate>
    """

    let requestBodyCommentsUpdate =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propertyupdate xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:set>
            <d:prop>
                <oc:message>%@</oc:message>
            </d:prop>
        </d:set>
    </d:propertyupdate>
    """

    public func getRequestBodyFile(createProperties: [NKProperties]?, removeProperties: [NKProperties] = []) -> String {
        let request = """
        <?xml version=\"1.0\" encoding=\"UTF-8\"?>
        <d:propfind xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
            <d:prop>
        """ + NKProperties.properties(createProperties: createProperties, removeProperties: removeProperties) + """
            </d:prop>
        </d:propfind>
        """
        return request
    }

    public func getRequestBodyFileExists() -> String {
        let request = """
        <?xml version=\"1.0\" encoding=\"UTF-8\"?>
        <d:propfind xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
            <d:prop>
                <d:getetag />
                <fileid xmlns=\"http://owncloud.org/ns\"/>
                <id xmlns=\"http://owncloud.org/ns\"/>
            </d:prop>
        </d:propfind>
        """
        return request
    }

    let requestBodyFileSetFavorite =
    """
    <?xml version=\"1.0\"?>
    <d:propertyupdate xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\">
        <d:set>
            <d:prop>
                <oc:favorite>%i</oc:favorite>
            </d:prop>
        </d:set>
    </d:propertyupdate>
    """

    let requestBodySystemTags =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propfind xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:prop>
            <oc:id />
            <oc:display-name />
            <nc:color />
        </d:prop>
    </d:propfind>
    """

    let requestBodyImageTags =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propfind xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:prop>
            <oc:id />
            <oc:display-name />
            <nc:color />
            <nc:files-assigned />
            <nc:reference-fileid />
        </d:prop>
    </d:propfind>
    """

    let requestBodySystemTagSetColor =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propertyupdate xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:set>
            <d:prop>
                <nc:color>%@</nc:color>
            </d:prop>
        </d:set>
    </d:propertyupdate>
    """

    func getRequestBodyFileListingFavorites(createProperties: [NKProperties]?, removeProperties: [NKProperties] = []) -> String {
        getRequestBodyFilterFiles(rule: "<oc:favorite>1</oc:favorite>", createProperties: createProperties, removeProperties: removeProperties)
    }

    func getRequestBodyFileListingTag(tagId: String, createProperties: [NKProperties]?, removeProperties: [NKProperties] = []) -> String {
        getRequestBodyFilterFiles(rule: "<oc:systemtag>\(tagId)</oc:systemtag>", createProperties: createProperties, removeProperties: removeProperties)
    }

    private func getRequestBodyFilterFiles(rule: String, createProperties: [NKProperties]?, removeProperties: [NKProperties]) -> String {
        let request = """
        <?xml version=\"1.0\"?>
        <oc:filter-files xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
            <d:prop>
        """ + NKProperties.properties(createProperties: createProperties, removeProperties: removeProperties) + """
            </d:prop>
            <oc:filter-rules>
                \(rule)
            </oc:filter-rules>
        </oc:filter-files>
        """
        return request
    }

    func getRequestBodySearchFileName(createProperties: [NKProperties]?, removeProperties: [NKProperties] = []) -> String {
        let request = """
        <?xml version=\"1.0\"?>
        <d:searchrequest xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:basicsearch>
            <d:select>
                <d:prop>
        """ + NKProperties.properties(createProperties: createProperties, removeProperties: removeProperties) + """
                </d:prop>
            </d:select>
            <d:from>
                <d:scope>
                    <d:href>%@</d:href>
                    <d:depth>%@</d:depth>
                </d:scope>
            </d:from>
            <d:where>
                <d:like>
                    <d:prop><d:displayname/></d:prop>
                    <d:literal>%@</d:literal>
                </d:like>
            </d:where>
        </d:basicsearch>
        </d:searchrequest>
        """
        return request
    }

    func getRequestBodySearchFileId(createProperties: [NKProperties]?, removeProperties: [NKProperties] = []) -> String {
        let request = """
        <?xml version=\"1.0\"?>
        <d:searchrequest xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:basicsearch>
            <d:select>
                <d:prop>
        """ + NKProperties.properties(createProperties: createProperties, removeProperties: removeProperties) + """
                </d:prop>
            </d:select>
            <d:from>
                <d:scope>
                    <d:href>/files/%@</d:href>
                    <d:depth>infinity</d:depth>
                </d:scope>
            </d:from>
            <d:where>
                <d:eq>
                    <d:prop><oc:fileid xmlns:oc=\"http://owncloud.org/ns\"/></d:prop>
                    <d:literal>%@</d:literal>
                </d:eq>
            </d:where>
        </d:basicsearch>
        </d:searchrequest>
        """
        return request
    }

    func getRequestBodySearchMedia(createProperties: [NKProperties]?, removeProperties: [NKProperties] = []) -> String {
        let request = """
        <?xml version=\"1.0\"?>
        <d:searchrequest xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:basicsearch>
        <d:select>
            <d:prop>
        """ + NKProperties.properties(createProperties: createProperties, removeProperties: removeProperties) + """
            </d:prop>
        </d:select>
            <d:from>
                <d:scope>
                    <d:href>%@</d:href>
                    <d:depth>infinity</d:depth>
                </d:scope>
            </d:from>
            <d:orderby>
                <d:order>
                    <d:prop><%@></d:prop>
                    <d:descending/>
                </d:order>
                <d:order>
                    <d:prop><d:displayname/></d:prop>
                    <d:descending/>
                </d:order>
            </d:orderby>
            <d:where>
                <d:and>
                <d:or>
                    <d:like>
                        <d:prop><d:getcontenttype/></d:prop>
                        <d:literal>image/%%</d:literal>
                    </d:like>
                    <d:like>
                        <d:prop><d:getcontenttype/></d:prop>
                        <d:literal>video/%%</d:literal>
                    </d:like>
                </d:or>
                <d:or>
                    <d:and>
                        <d:lt>
                            <d:prop><%@></d:prop>
                            <d:literal>%@</d:literal>
                        </d:lt>
                        <d:gt>
                            <d:prop><%@></d:prop>
                            <d:literal>%@</d:literal>
                        </d:gt>
                    </d:and>
                </d:or>
                </d:and>
            </d:where>
            <d:limit>
                <d:nresults>%@</d:nresults>
            </d:limit>
        </d:basicsearch>
        </d:searchrequest>
        """
        return request
    }

    let requestBodyTrash =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propfind xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:prop>
    """ + NKProperties.trashProperties() + """
        </d:prop>
    </d:propfind>
    """

    let requestBodyLivephoto =
    """
    <?xml version=\"1.0\" encoding=\"UTF-8\"?>
    <d:propertyupdate xmlns:d=\"DAV:\" xmlns:oc=\"http://owncloud.org/ns\" xmlns:nc=\"http://nextcloud.org/ns\">
        <d:set>
            <d:prop>
                <nc:metadata-files-live-photo>%@</nc:metadata-files-live-photo>
            </d:prop>
        </d:set>
    </d:propertyupdate>
    """

    public init(nkCommonInstance: NKCommon) {
        self.nkCommonInstance = nkCommonInstance
        super.init()
    }

    func convertDataAppPassword(data: Data) -> String? {
        let xml = XML.parse(data)
        return xml["ocs", "data", "apppassword"].text
    }

    static func davFileLocation(
        for href: String,
        origin: String,
        webroot: (decoded: [String], acceptsRaw: Bool, literalPrefix: String?),
        filesRoot: (components: [String], userId: String)
    ) -> (path: String, fileName: String, serverUrl: String, isFilesRoot: Bool) {
        let fileNamePath = href.last == "/" ? String(href.dropLast()) : href
        let parentPath = (fileNamePath as NSString).deletingLastPathComponent + "/"
        let slash = UInt8(ascii: "/")
        let hasAbsoluteParent = parentPath.utf8.first == slash
        let parentComponents = parentPath.utf8.split(separator: slash, omittingEmptySubsequences: false)
            .dropFirst()
            .map { String(decoding: $0, as: UTF8.self) }
        let responseWebroot = parentComponents.prefix(webroot.decoded.count)
        let matchesRawWebroot = hasAbsoluteParent
            && webroot.acceptsRaw
            && responseWebroot.elementsEqual(webroot.decoded) { $0.utf8.elementsEqual($1.utf8) }
        let davComponents = parentComponents.dropFirst(webroot.decoded.count)

        let path: String
        if matchesRawWebroot, let literalPrefix = webroot.literalPrefix {
            let davPath = davComponents.joined(separator: "/")
            path = davPath.removingPercentEncoding.map { literalPrefix + $0 } ?? ""
        } else {
            path = parentPath.removingPercentEncoding ?? ""
        }
        let fileName = davFileName(fromComponent: (fileNamePath as NSString).lastPathComponent)

        // Split before decoding so an encoded slash cannot stand in for a path separator.
        let isFilesRoot = hasAbsoluteParent
            && fileName.utf8.elementsEqual(filesRoot.userId.utf8)
            && (
                matchesRawWebroot
                || responseWebroot.elementsEqual(webroot.decoded, by: decodedDAVPathComponentMatches)
            )
            && davComponents.dropLast().elementsEqual(filesRoot.components, by: decodedDAVPathComponentMatches)
        // Strip the slash byte without removing a preceding Unicode character.
        let serverPath = isFilesRoot ? path + filesRoot.userId : String(decoding: path.utf8.dropLast(), as: UTF8.self)
        return (path, fileName, origin + serverPath, isFilesRoot)
    }

    func convertDataFile(
        xmlData: Data,
        nkSession: NKSession,
        rootFileName: String,
        showHiddenFiles: Bool,
        includeHiddenFiles: [String],
        requestURL: URL?
    ) async -> [NKFile] {
        var files: [NKFile] = []
        var filesRootResponses: [NKFile] = []
        // Use request escaping for literal percent signs. The whole-URL encoder can invalidate an IPv6 host.
        let encodedBasePath = nkSession.urlBase.urlEncoded.flatMap { URLComponents(string: $0)?.percentEncodedPath }
            ?? URLComponents(string: nkSession.urlBase)?.percentEncodedPath
            ?? ""
        let webrootComponents = encodedBasePath.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        let filesRootComponents = (nkSession.dav + "/files").split(separator: "/").map(String.init)
        let davUserId = nkSession.userId.isEmpty ? nkSession.user : nkSession.userId
        guard let baseUrl = self.nkCommonInstance.getHostName(urlString: nkSession.urlBase) else {
            return files
        }

        let requestPath = requestURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.percentEncodedPath }
        let requestedWebroot = requestPath?.split(separator: "/", omittingEmptySubsequences: false)
            .dropFirst()
            .prefix(webrootComponents.count)
            .map(String.init)
        let requestOrigin = requestURL.flatMap { self.nkCommonInstance.getHostName(urlString: $0.absoluteString) }
        // SabreDAV can copy the raw webroot into href. The request tells us whether its percent signs are literal.
        let hasLiteralPercent = webrootComponents.contains { $0.contains("%") }
        let acceptsLiteralWebroot = hasLiteralPercent
            && requestOrigin?.caseInsensitiveCompare(baseUrl) == .orderedSame
            && requestedWebroot?.elementsEqual(webrootComponents, by: decodedDAVPathComponentMatches) == true
        let webroot = (
            decoded: webrootComponents,
            acceptsRaw: !hasLiteralPercent || acceptsLiteralWebroot,
            literalPrefix: acceptsLiteralWebroot ? "/" + webrootComponents.joined(separator: "/") + "/" : nil
        )
        let filesRoot = (components: filesRootComponents, userId: davUserId)
        let xml = XML.parse(xmlData)
        guard let document = xml.element else { return files }
        let declaredPrefixes = normalizeDAVResponseNamespaces(in: document)
        let elements = xml["d:multistatus", "d:response"]

        for element in elements {
            var file = NKFile()
            var isFilesRoot = false
            if let href = element["d:href"].text {
                // Hidden File/Directory/Sub of directoty
                if !showHiddenFiles {
                    let componentsPath = (href as NSString).pathComponents
                    let componentsFiltered = componentsPath.filter { $0.hasPrefix(".") }
                    if includeHiddenFiles.isEmpty {
                        if !componentsFiltered.isEmpty {
                            continue
                        }
                    } else {
                        let includeHiddenFilesFilter = componentsPath.filter { includeHiddenFiles.contains($0) }
                        if includeHiddenFilesFilter.isEmpty && !componentsFiltered.isEmpty {
                            continue
                        }
                    }
                }

                // account
                file.account = nkSession.account

                let location = Self.davFileLocation(
                    for: href,
                    origin: baseUrl,
                    webroot: webroot,
                    filesRoot: filesRoot
                )
                file.path = location.path
                file.fileName = location.isFilesRoot ? rootFileName : location.fileName
                file.serverUrl = location.serverUrl
                isFilesRoot = location.isFilesRoot
            }

            // Listings accept all 2xx values. Only an HTTP 200 group can confirm a lock.
            var unconfirmed = Set<String>()
            let properties = successfulDAVProperties(in: element) { status, nodes in
                if status != "HTTP/1.1 200 OK",
                   status.range(of: #"^HTTP/[0-9]+(?:\.[0-9]+)? 200(?: .*)?\z"#, options: .regularExpression) == nil {
                    unconfirmed.formUnion(nodes.map(\.name))
                }
            }
            let lock = properties["nc:lock"].element

            func recordLockProperty(_ key: NKProperties, _ node: XML.Element) {
                guard declaredPrefixes,
                      lock != nil,
                      node.childElements.isEmpty,
                      node.CDATA == nil,
                      !unconfirmed.contains(node.name)
                else { return }
                file.explicitLockProperties.insert(key)
            }

            if let getlastmodified = properties["d:getlastmodified"].text,
               let date = getlastmodified.parsedDate(using: "EEE, dd MMM y HH:mm:ss zzz") {
                file.date = date
            }

            if let creationtime = properties["nc:creation_time"].double, creationtime > 0 {
                file.creationDate = Date(timeIntervalSince1970: creationtime)
            }

            if let uploadtime = properties["nc:upload_time"].double, uploadtime > 0 {
                file.uploadDate = Date(timeIntervalSince1970: uploadtime)
            }

            if let node = properties["d:getetag"].element, let getetag = node.text {
                file.etag = getetag.replacingOccurrences(of: "\"", with: "")
                if getetag == file.etag || getetag == "\"\(file.etag)\"" {
                    recordLockProperty(.getetag, node)
                }
            }

            if let getcontenttype = properties["d:getcontenttype"].text {
                file.contentType = getcontenttype
            }

            if let dataFingerprint = properties["oc:data-fingerprint"].text {
                file.dataFingerprint = dataFingerprint
            }

            if let downloadURL = properties["oc:downloadURL"].text {
                file.downloadURL = downloadURL
            }

            if let note = properties["nc:note"].text {
                file.note = note
            }

            if let sharePermissionsCollaborationServices = properties["x1:share-permissions"].int {
                file.sharePermissionsCollaborationServices = sharePermissionsCollaborationServices
            }

            if let sharePermissionsCloudMesh = properties["x2:share-permissions"].text {
                let elements = sharePermissionsCloudMesh.components(separatedBy: ",")
                for element in elements {
                    let result = (element as String).replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "").replacingOccurrences(of: "\"", with: "")
                    file.sharePermissionsCloudMesh.append(result)
                }
            }

            let checksums = properties["oc:checksums", "oc:checksum"]
                .compactMap { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            file.checksums = checksums.joined(separator: " ")

            let resourcetypeElement = properties["d:resourcetype"]
            if resourcetypeElement["d:collection"].error == nil {
                file.directory = true
                file.contentType = "httpd/unix-directory"
            } else {
                if let resourcetype = properties["d:resourcetype"].text {
                    file.resourceType = resourcetype
                }
            }

            if let quotaavailablebytes = properties["d:quota-available-bytes"].text {
                file.quotaAvailableBytes = Int64(quotaavailablebytes) ?? 0
            }

            if let quotausedbytes = properties["d:quota-used-bytes"].text {
                file.quotaUsedBytes = Int64(quotausedbytes) ?? 0
            }

            if let permissions = properties["oc:permissions"].text {
                file.permissions = permissions
            }

            if let node = properties["oc:id"].element, let ocId = node.text {
                file.ocId = ocId
                recordLockProperty(.id, node)
            }

            if let fileId = properties["oc:fileid"].text {
                file.fileId = fileId
            }

            if let size = properties["oc:size"].text {
                file.size = Int64(size) ?? 0
            }

            for shareTypesElement in properties["oc:share-types"] {
                if let shareTypes = shareTypesElement["oc:share-type"].int {
                    file.shareType.append(shareTypes)
                }
            }

            if let favorite = properties["oc:favorite"].text {
                file.favorite = (favorite as NSString).boolValue
            }

            if let ownerid = properties["oc:owner-id"].text {
                file.ownerId = ownerid
            }

            if let ownerdisplayname = properties["oc:owner-display-name"].text {
                file.ownerDisplayName = ownerdisplayname
            }

            if let commentsunread = properties["oc:comments-unread"].text {
                file.commentsUnread = (commentsunread as NSString).boolValue
            }

            if let encrypted = properties["nc:is-encrypted"].text {
                file.e2eEncrypted = (encrypted as NSString).boolValue
            }

            if let haspreview = properties["nc:has-preview"].text {
                file.hasPreview = (haspreview as NSString).boolValue
            }

            if let mounttype = properties["nc:mount-type"].text {
                file.mountType = mounttype
            }

            if let richWorkspace = properties["nc:rich-workspace"].text {
                file.richWorkspace = richWorkspace
            }

            if let lock {
                // files_lock serializes false as an empty element.
                let value = lock.text ?? "0"
                file.lock = (Int(value) ?? 0) > 0
                if value == "0" || value == "1" {
                    recordLockProperty(.lock, lock)
                }
            }

            if let node = properties["nc:lock-owner"].element, let lockOwner = node.text {
                file.lockOwner = lockOwner
                recordLockProperty(.lockowner, node)
            }
            if let lockOwnerEditor = properties["nc:lock-owner-editor"].text {
                file.lockOwnerEditor = lockOwnerEditor
            }
            if let node = properties["nc:lock-owner-type"].element, let value = node.text, let lockOwnerType = Int(value) {
                file.lockOwnerType = lockOwnerType
                if value == String(lockOwnerType) {
                    recordLockProperty(.lockownertype, node)
                }
            }
            if let lockOwnerDisplayName = properties["nc:lock-owner-displayname"].text {
                file.lockOwnerDisplayName = lockOwnerDisplayName
            }
            if let node = properties["nc:lock-token"].element, let token = node.text {
                file.lockToken = token
                recordLockProperty(.lockToken, node)
            }
            if let lockTime = properties["nc:lock-time"].int {
                file.lockTime = Date(timeIntervalSince1970: TimeInterval(lockTime))
            }
            if let lockTimeOut = properties["nc:lock-timeout"].int, lockTimeOut > 0 {
                file.lockTimeOut = file.lockTime?.addingTimeInterval(TimeInterval(lockTimeOut))
            }

            let tags: [NKTag] = NKTag.parse(systemTagElements: properties["nc:system-tags", "nc:system-tag"])
            file.tags.append(contentsOf: tags)

            // NC27 -----
            if let latitude = properties["nc:file-metadata-gps", "latitude"].double {
                file.latitude = latitude
            }
            if let longitude = properties["nc:file-metadata-gps", "longitude"].double {
                file.longitude = longitude
            }
            if let altitude = properties["nc:file-metadata-gps", "altitude"].double {
                file.altitude = altitude
            }

            if let width = properties["nc:file-metadata-size", "width"].double {
                file.width = width
            }
            if let height = properties["nc:file-metadata-size", "height"].double {
                file.height = height
            }
            // ----------

            // ----- NC28
            if let latitude = properties["nc:metadata-photos-gps", "latitude"].double {
                file.latitude = latitude
            }
            if let longitude = properties["nc:metadata-photos-gps", "longitude"].double {
                file.longitude = longitude
            }
            if let altitude = properties["nc:metadata-photos-gps", "altitude"].double {
                file.altitude = altitude
            }

            if let width = properties["nc:metadata-photos-size", "width"].double {
                file.width = width
            }
            if let height = properties["nc:metadata-photos-size", "height"].double {
                file.height = height
            }
            // ----------

            if let livePhotoFile = properties["nc:metadata-files-live-photo"].text {
                file.livePhotoFile = livePhotoFile
                file.isFlaggedAsLivePhotoByServer = true
            }

            if let hidden = properties["nc:hidden"].text {
                file.hidden = (hidden as NSString).boolValue
            }

            if let datePhotosOriginal = properties["nc:metadata-photos-original_date_time"].double, datePhotosOriginal > 0 {
                file.datePhotosOriginal = Date(timeIntervalSince1970: datePhotosOriginal)
            }

            let exifPhotosElements = properties["nc:metadata-photos-exif"]
            if let element = exifPhotosElements.element {
                for child in element.childElements {
                    file.exifPhotos.append([child.name: child.text])
                }
            }

            file.placePhotos = properties["nc:metadata-photos-place"].text

            for downloadLimit in properties["nc:share-download-limits", "nc:share-download-limit"] {
                guard let token = downloadLimit["nc:token"].text else {
                    continue
                }

                guard let limit = downloadLimit["nc:limit"].int else {
                    continue
                }

                guard let count = downloadLimit["nc:count"].int else {
                    continue
                }

                file.downloadLimits.append(NKDownloadLimit(count: count, limit: limit, token: token))
            }

            let results = await self.nkCommonInstance.typeIdentifiers.getInternalType(fileName: file.fileName, mimeType: file.contentType, directory: file.directory, account: nkSession.account)

            file.contentType = results.mimeType
            file.iconName = results.iconName
            file.name = "files"
            file.classFile = results.classFile
            file.typeIdentifier = results.typeIdentifier

            file.urlBase = nkSession.urlBase
            file.user = nkSession.user
            file.userId = nkSession.userId

            if isFilesRoot {
                filesRootResponses.append(file)
            } else {
                files.append(file)
            }
        }

        // Live photo detect
        files = files.sorted {
            return ($0.serverUrl, ($0.fileName as NSString).deletingPathExtension, $0.classFile) < ($1.serverUrl, ($1.fileName as NSString).deletingPathExtension, $1.classFile)
        }
        for index in files.indices {
            if !files[index].livePhotoFile.isEmpty || files[index].directory {
                continue
            }
            if index < files.count - 1,
               (files[index].fileName as NSString).deletingPathExtension == (files[index + 1].fileName as NSString) .deletingPathExtension,
               files[index].classFile == NKTypeClassFile.image.rawValue,
               files[index + 1].classFile == NKTypeClassFile.video.rawValue {
                files[index].livePhotoFile = files[index + 1].fileId
                files[index + 1].livePhotoFile = files[index].fileId
            }
        }

        // Callers expect the Files root before entries in its listing.
        files.insert(contentsOf: filesRootResponses, at: 0)
        return files
    }

    private static let davNamespacePrefixes = [
        "DAV:": "d",
        "http://owncloud.org/ns": "oc",
        "http://nextcloud.org/ns": "nc",
        "http://open-collaboration-services.org/ns": "x1",
        "http://open-cloud-mesh.org/ns": "x2"
    ]

    // SwiftyXMLParser exposes qualified names and xmlns declarations. Resolve scoped declarations
    // to the prefixes used by the DAV property accessors.
    @discardableResult
    private func normalizeDAVResponseNamespaces(
        in element: XML.Element,
        inheritedNamespaces: [String: String] = [:]
    ) -> Bool {
        var namespaces = inheritedNamespaces
        for (attribute, namespace) in element.attributes {
            if attribute == "xmlns" {
                namespaces[""] = namespace
            } else if attribute.hasPrefix("xmlns:") {
                namespaces[String(attribute.dropFirst("xmlns:".count))] = namespace
            }
        }

        let normalized = Self.normalizedDAVName(
            element.name,
            namespaces: namespaces,
            defaultNamespace: namespaces[""]
        )

        // Keep the original spelling for listings that use undeclared prefixes.
        element.name = normalized ?? element.name
        var declaredPrefixes = normalized != nil
        if element.name == "nc:system-tag" {
            element.attributes = element.attributes.reduce(into: [:]) { attributes, attribute in
                let name = Self.normalizedDAVName(
                    attribute.key,
                    namespaces: namespaces,
                    defaultNamespace: nil
                )
                attributes[name ?? attribute.key] = attribute.value
            }
        }

        // EXIF metadata exposes its child names verbatim.
        guard element.name != "nc:metadata-photos-exif" else { return declaredPrefixes }
        for child in element.childElements {
            if !normalizeDAVResponseNamespaces(in: child, inheritedNamespaces: namespaces) {
                declaredPrefixes = false
            }
        }
        return declaredPrefixes
    }

    private static func normalizedDAVName(
        _ name: String,
        namespaces: [String: String],
        defaultNamespace: String?
    ) -> String? {
        let nameParts = name.split(separator: ":", maxSplits: 1)
        let namespace = nameParts.count == 2 ? namespaces[String(nameParts[0])] : defaultNamespace
        guard let namespace, !namespace.isEmpty, let localName = nameParts.last else {
            return nameParts.count == 2 ? nil : name
        }
        if let canonicalPrefix = davNamespacePrefixes[namespace] {
            return "\(canonicalPrefix):\(localName)"
        }
        return "{\(namespace)}\(localName)"
    }

    private func successfulDAVProperties(in response: XML.Accessor, inspectGroup: ((String, [XML.Element]) -> Void)? = nil) -> XML.Accessor {
        let elements = response["d:propstat"].flatMap { propstat -> [XML.Element] in
            guard let status = propstat["d:status"].text,
                  let value = status.split(whereSeparator: \.isWhitespace).dropFirst().first,
                  let code = Int(value),
                  (200..<300).contains(code)
            else {
                return []
            }
            let properties = propstat["d:prop"].element?.childElements ?? []
            inspectGroup?(status, properties)
            return properties
        }

        return XML.Accessor(XML.Element(name: "d:prop", childElements: elements))
    }

    private func trashPathComponents(_ href: String, origin: String) -> [String]? {
        guard let url = URLComponents(string: href),
              url.query == nil,
              url.fragment == nil,
              url.user == nil,
              url.password == nil,
              url.percentEncodedPath.hasPrefix("/")
        else { return nil }

        if url.scheme != nil || url.host != nil {
            guard nkCommonInstance.getHostName(urlString: href)?.caseInsensitiveCompare(origin) == .orderedSame
            else { return nil }
        }

        // Split before decoding so an escaped slash cannot change the parent of an item.
        var components: [String] = []
        for part in url.percentEncodedPath.utf8.split(separator: UInt8(ascii: "/")) {
            guard let name = String(decoding: part, as: UTF8.self).removingPercentEncoding,
                  isSingleDAVPathComponent(name)
            else { return nil }
            components.append(name)
        }
        return components
    }

    func convertDataTrash(xmlData: Data, nkSession: NKSession, requestURL: URL) async -> [NKTrash]? {
        let xml = XML.parse(xmlData)
        guard let document = xml.element,
              let origin = nkCommonInstance.getHostName(urlString: nkSession.urlBase)
        else { return nil }
        normalizeDAVResponseNamespaces(in: document)

        // SabreDAV may return the literal webroot, while a proxy may collapse separators
        // and resolve dot segments. Only normalize those segments in the configured root.
        let encodedRoot = nkSession.urlBase.urlEncoded.flatMap { URLComponents(string: $0)?.percentEncodedPath } ?? ""
        let parts = encodedRoot.split(separator: "/")
        var canonicalParts: [Substring] = []
        for part in parts {
            switch part {
            case ".": continue
            case "..": _ = canonicalParts.popLast()
            default: canonicalParts.append(part)
            }
        }
        let canonicalRoot = canonicalParts.map { "/" + $0 }.joined()
        let collapsedRoot = parts.map { "/" + $0 }.joined()
        let prefixes = [encodedRoot, collapsedRoot, canonicalRoot].flatMap { root in
            [root, root.removingPercentEncoding ?? root]
        }.filter { !$0.isEmpty && $0 != canonicalRoot }

        func normalizedHref(_ href: String) -> String {
            let prefix = href.utf8.first == UInt8(ascii: "/") ? "" : origin
            for root in prefixes {
                let literal = prefix + root + "/"
                if href.utf8.starts(with: literal.utf8) {
                    let suffix = String(decoding: href.utf8.dropFirst(literal.utf8.count), as: UTF8.self)
                    return prefix + canonicalRoot + "/" + suffix
                }
            }
            return href
        }

        guard let requestedPath = trashPathComponents(normalizedHref(requestURL.absoluteString), origin: origin)
        else { return nil }
        let parent = origin + "/" + requestedPath.joined(separator: "/") + "/"
        var files: [NKTrash] = []
        var foundCollection = false
        for element in xml["d:multistatus", "d:response"] {
            let properties = successfulDAVProperties(in: element)
            let resourceType = properties["d:resourcetype"]
            guard resourceType.element != nil,
                  let href = element["d:href"].element?.text,
                  let path = trashPathComponents(normalizedHref(href), origin: origin),
                  path.starts(with: requestedPath, by: { $0.utf8.elementsEqual($1.utf8) })
            else { return nil }

            // A depth-1 PROPFIND includes the collection itself, in no particular order.
            let directory = resourceType["d:collection"].error == nil
            if path.count == requestedPath.count {
                guard directory, !foundCollection else { return nil }
                foundCollection = true
                continue
            }
            guard path.count == requestedPath.count + 1, let name = path.last else { return nil }

            var file = NKTrash()
            file.filePath = parent
            file.fileName = name

            if let getlastmodified = properties["d:getlastmodified"].text,
               let date = getlastmodified.parsedDate(using: "EEE, dd MMM y HH:mm:ss zzz") {
                file.date = date
            }

            if let getcontenttype = properties["d:getcontenttype"].text {
                file.contentType = getcontenttype
            }

            if directory {
                file.directory = true
                file.contentType = "httpd/unix-directory"
            }

            if let ocId = properties["oc:id"].text {
                file.ocId = ocId
            }

            if let fileId = properties["oc:fileid"].text {
                file.fileId = fileId
            }

            if let haspreview = properties["nc:has-preview"].text {
                file.hasPreview = (haspreview as NSString).boolValue
            }

            if let size = properties["oc:size"].text {
                file.size = Int64(size) ?? 0
            }

            if let trashbinFileName = properties["nc:trashbin-filename"].text {
                file.trashbinFileName = trashbinFileName
            }

            if let trashbinOriginalLocation = properties["nc:trashbin-original-location"].text {
                file.trashbinOriginalLocation = trashbinOriginalLocation
            }

            if let trashbinDeletionTime = properties["nc:trashbin-deletion-time"].double {
                file.trashbinDeletionTime = Date(timeIntervalSince1970: trashbinDeletionTime)
            }

            let results = await self.nkCommonInstance.typeIdentifiers.getInternalType(fileName: file.trashbinFileName, mimeType: file.contentType, directory: file.directory, account: nkSession.account)

            file.contentType = results.mimeType
            file.classFile = results.classFile
            file.iconName = results.iconName
            file.typeIdentifier = results.typeIdentifier

            files.append(file)
        }

        return foundCollection ? files : nil
    }

    func convertDataComments(xmlData: Data) -> [NKComments] {
        var items: [NKComments] = []
        let xml = XML.parse(xmlData)
        let elements = xml["d:multistatus", "d:response"]

        for element in elements {
            let item = NKComments()

            if let value = element["d:href"].text {
                item.path = value
            }

            if let value = element["d:propstat", "d:prop", "oc:actorDisplayName"].text {
                item.actorDisplayName = value
            }

            if let value = element["d:propstat", "d:prop", "oc:actorId"].text {
                item.actorId = value
            }

            if let value = element["d:propstat", "d:prop", "oc:actorType"].text {
                item.actorType = value
            }

            if let creationDateTime = element["d:propstat", "d:prop", "oc:creationDateTime"].text,
               let date = creationDateTime.parsedDate(using: "EEE, dd MMM y HH:mm:ss zzz") {
                item.creationDateTime = date
            }

            if let value = element["d:propstat", "d:prop", "oc:isUnread"].text {
                item.isUnread = (value as NSString).boolValue
            }

            if let value = element["d:propstat", "d:prop", "oc:message"].text {
                item.message = value
            }

            if let value = element["d:propstat", "d:prop", "oc:id"].text {
                item.messageId = value
            }

            if let value = element["d:propstat", "d:prop", "oc:objectId"].text {
                item.objectId = value
            }

            if let value = element["d:propstat", "d:prop", "oc:objectType"].text {
                item.objectType = value
            }

            if let value = element["d:propstat", "d:prop", "oc:verb"].text {
                item.verb = value
            }

            if let value = element["d:propstat", "d:status"].text, value.contains("200") {
                items.append(item)
            }
        }

        return items
    }
}
