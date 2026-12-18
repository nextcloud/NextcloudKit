// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import NextcloudKit

///
/// The login asks the user to import a client certificate, then retries ``retry``.
///
struct ClientCertificateImportRequest: Identifiable {
    let id = UUID()

    /// The server the certificate is for.
    let host: URL

    /// The server's refusal: a client certificate error, or a 403 for which the user chose to import one.
    let error: NKError

    let retry: LoginStep

    /// Why the sheet asks for a certificate.
    var reason: String {
        error.kind == .forbidden ? Self.refusedAccessMessage : error.localizedGenericMessage
    }

    static var refusedAccessMessage: String {
        String(localized: "The server refused access. It may need a client certificate.", bundle: .module, comment: "Login error message when the server refused access, which may mean it wants a client certificate.")
    }
}
