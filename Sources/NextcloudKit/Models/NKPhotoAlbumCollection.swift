// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The album collections of the Photos app, under `remote.php/dav/photos/<user>/`.
public enum NKPhotoAlbumCollection: String, Sendable {
    /// The albums the user owns.
    case albums
    /// The albums other users share with the user, directly or through a group.
    /// Their names end with the owner's user ID in parentheses, for example `Holiday (alice)`.
    case sharedAlbums = "sharedalbums"
}
