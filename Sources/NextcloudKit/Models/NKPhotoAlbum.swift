// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public struct NKPhotoAlbum: Identifiable, Hashable, Sendable {
    public let account: String
    public let href: String
    public let lastPhotoId: String?
    public let itemCount: Int?
    public let location: String?
    public let dateRange: String?
    /// The text of `nc:collaborators`. The server sends a list of elements, so this holds no
    /// collaborator data: use `collaboratorList`.
    public let collaborators: String?
    /// The users, groups and public links the album is shared with. For a shared album, only its owner.
    public let collaboratorList: [NKPhotoAlbumCollaborator]
    /// The album title from `nc:original-name`. For a shared album it includes the owner,
    /// for example `Holiday (alice)`; `displayName` leaves it out.
    public let originalName: String?

    /// Stable identity scoped to the account, independent of album metadata.
    public var id: String { "\(account.utf8.count):\(account)\(href)" }

    /// The album name decoded from the last component of its DAV path.
    public var name: String {
        guard let component = href.split(separator: "/").last else { return href }
        return String(component).removingPercentEncoding ?? String(component)
    }

    /// Whether this is an album another user shares with the account (`NKPhotoAlbumCollection.sharedAlbums`).
    public var isShared: Bool {
        collection == .sharedAlbums
    }

    /// The collection to pass to the album calls for this album, read from its DAV path.
    public var collection: NKPhotoAlbumCollection {
        let components = href.split(separator: "/")
        guard components.count >= 2 else { return .albums }
        return NKPhotoAlbumCollection(rawValue: String(components[components.count - 2])) ?? .albums
    }

    /// The name to show. For a shared album, the name without the owner's user ID in parentheses.
    public var displayName: String {
        guard isShared, let owner = collaboratorList.first?.id, !owner.isEmpty else { return name }
        let suffix = " (\(owner))"
        guard name.hasSuffix(suffix), name.count > suffix.count else { return name }
        return String(name.dropLast(suffix.count))
    }

    /// Dates supplied by the server, or nil when the date range is missing or invalid.
    public let startDate: Date?
    public let endDate: Date?

    public init(account: String,
                href: String,
                lastPhotoId: String? = nil,
                itemCount: Int? = nil,
                location: String? = nil,
                dateRange: String? = nil,
                collaborators: String? = nil,
                collaboratorList: [NKPhotoAlbumCollaborator] = [],
                originalName: String? = nil) {
        self.account = account
        self.href = href
        self.lastPhotoId = lastPhotoId
        self.itemCount = itemCount
        self.location = location
        self.dateRange = dateRange
        self.collaborators = collaborators
        self.collaboratorList = collaboratorList
        self.originalName = originalName

        if let data = dateRange?.data(using: .utf8),
           let range = try? JSONDecoder().decode([String: TimeInterval].self, from: data),
           let start = range["start"], let end = range["end"],
           start.isFinite, end.isFinite, start <= end {
            self.startDate = Date(timeIntervalSince1970: start)
            self.endDate = Date(timeIntervalSince1970: end)
        } else {
            self.startDate = nil
            self.endDate = nil
        }
    }
}
