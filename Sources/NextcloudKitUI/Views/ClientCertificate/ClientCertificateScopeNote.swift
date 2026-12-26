// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

///
/// Explains which server receives a client certificate and that it stays on this device.
///
struct ClientCertificateScopeNote: View {
    let serverURL: URL?

    var body: some View {
        if let host = serverURL?.host {
            Text("Only \(host) receives this certificate. It stays on this device and doesn't move to a new one.", bundle: .module, comment: "Explanation that a client certificate is presented only to one server and isn't transferred to a new device. The placeholder is the server's host name.")
        }
    }
}
