// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

///
/// Where the login page of the login flow is shown.
///
enum LoginPagePresentation: Hashable {
    /// An ephemeral browser session, which can't present client certificates imported into the app.
    case browser

    /// A non-persistent web view in the app, which presents the client certificate bound to the login host.
    case webView
}
