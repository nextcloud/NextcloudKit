// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// One item of a folder listing, built from the `NKFile` that `readFileOrFolderAsync` returns.
///
struct FileRow: View {
    let file: NKFile

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text(file.fileName)

                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: file.directory ? "folder.fill" : "doc")
        }
    }

    private var details: String {
        let date = file.date.formatted(date: .abbreviated, time: .shortened)

        if file.directory {
            return date
        }

        return "\(file.size.formatted(.byteCount(style: .file))) · \(date)"
    }
}
