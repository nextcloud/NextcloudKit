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

    /// The server's refusal that led here; `nil` when the user asked to import a certificate.
    let error: NKError?

    let retry: LoginStep
}
