// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import NextcloudKit

final class BackgroundTransferDelegate: NextcloudKitDelegate {
    private let onLocation: @Sendable (String, String) -> Void

    init(onLocation: @escaping @Sendable (String, String) -> Void) {
        self.onLocation = onLocation
    }

    func downloadProgress(
        _ progress: Float,
        totalBytes: Int64,
        totalBytesExpected: Int64,
        fileName: String,
        serverUrl: String,
        session: URLSession,
        task: URLSessionTask
    ) {
        onLocation(fileName, serverUrl)
    }

    func uploadProgress(
        _ progress: Float,
        totalBytes: Int64,
        totalBytesExpected: Int64,
        fileName: String,
        serverUrl: String,
        session: URLSession,
        task: URLSessionTask
    ) {
        onLocation(fileName, serverUrl)
    }

    func downloadComplete(fileName: String, serverUrl: String, allHeaderFields: [AnyHashable: Any]?, task: URLSessionTask, error: NKError) {
        onLocation(fileName, serverUrl)
    }

    func uploadComplete(fileName: String, serverUrl: String, allHeaderFields: [AnyHashable: Any]?, task: URLSessionTask, error: NKError) {
        onLocation(fileName, serverUrl)
    }
}
