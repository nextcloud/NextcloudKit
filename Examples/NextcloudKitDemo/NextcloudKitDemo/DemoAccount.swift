// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit

///
/// The account the demo is logged in with.
///
/// NextcloudKit identifies a session by a free-form `account` string. Every API takes it as its
/// `account:` parameter to pick the server address and credentials of that session. The Nextcloud
/// apps use `"<user> <urlBase>"`, which stays unique when one user logs in on several servers.
///
struct DemoAccount: Equatable, Sendable {
    /// The identifier passed as `account:` to every NextcloudKit API.
    let account: String

    /// The server address, for example `https://cloud.example.com`.
    let urlBase: String

    /// The login name entered by the user.
    let user: String

    /// The user id on the server, which may differ from the login name (e.g. LDAP accounts).
    let userId: String

    /// The name to show in the user interface.
    let displayName: String

    /// Whether the server supports unified sharing, which the sharing screen of NextcloudKitUI needs.
    let isUnifiedSharingEnabled: Bool

    ///
    /// The WebDAV address of the user's files, for example
    /// `https://cloud.example.com/remote.php/dav/files/alice`.
    ///
    /// File APIs such as `readFileOrFolderAsync` take full WebDAV addresses built from this one.
    ///
    var homeServerUrl: String {
        NKDav.homeURLStringNoSlash(urlBase: urlBase, userId: userId)
    }
}
