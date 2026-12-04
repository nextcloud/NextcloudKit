// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import NextcloudKit

///
/// Turns an `NKError` into an error SwiftUI can show.
///
/// NextcloudKit never throws from its APIs: each one returns an `NKError`, which is `.success`
/// when the request worked. Compare against `.success` and read `errorCode` and
/// `errorDescription` otherwise.
///
struct DemoError: LocalizedError {
    let error: NKError

    var errorDescription: String? {
        "\(error.errorDescription) (\(error.errorCode))"
    }
}
