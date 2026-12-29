// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import NextcloudKit
@testable import NextcloudKitUI
import Testing

@Suite("Client certificate banner")
@MainActor
struct ClientCertificateBannerTests {
    private let required = NKError(errorCode: NSURLErrorClientCertificateRequired, kind: .clientCertificateRequired)
    private let rejected = NKError(errorCode: NSURLErrorClientCertificateRejected, kind: .clientCertificateRejected)
    private let forbidden = NKError(errorCode: 403, kind: .forbidden)
    private let account = "admin https://cloud.example.com"
    private let banner = ClientCertificateBanner()
    private var scene: ObjectIdentifier { ObjectIdentifier(banner) }

    @Test("A certificate error blocks the app every time")
    func certificateErrorBlocks() {
        #expect(banner.willShow(for: required, account: account, sceneID: scene) == true)
        #expect(banner.willShow(for: rejected, account: account, sceneID: scene) == true)
        #expect(banner.willShow(for: required, account: account, sceneID: scene) == true)
    }

    @Test("A 403 can be dismissed and shows once per account in every window")
    func forbiddenShowsOncePerAccount() {
        #expect(banner.willShow(for: forbidden, account: account, sceneID: scene) == false)
        #expect(banner.willShow(for: forbidden, account: account, sceneID: scene) == nil)
        #expect(banner.willShow(for: forbidden, account: "admin https://other.example.com", sceneID: scene) == false)
        #expect(banner.willShow(for: forbidden, account: account, sceneID: ObjectIdentifier(Self.self)) == false)
    }

    @Test("A refused account still gets the blocking banner for a certificate error")
    func certificateErrorAfterRefusal() {
        _ = banner.willShow(for: forbidden, account: account, sceneID: scene)

        #expect(banner.willShow(for: required, account: account, sceneID: scene) == true)
    }
}
