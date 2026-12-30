// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import NextcloudKit
@testable import NextcloudKitUI
import Testing
import UIKit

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

    @Test("After a pause the server is checked only if a request failed or a certificate changed")
    func pauseChecksServerWhenNeeded() {
        banner.startPause(account: account, generation: 1, sceneID: scene)
        #expect(banner.endPause(generation: 1, sceneID: scene) == nil)

        banner.startPause(account: account, generation: 1, sceneID: scene)
        #expect(banner.endPause(generation: 2, sceneID: scene) == account)

        banner.startPause(account: account, generation: 1, sceneID: scene)
        #expect(banner.isPaused(notingErrorOf: account, sceneID: scene))
        #expect(banner.endPause(generation: 1, sceneID: scene) == account)
        #expect(!banner.isPaused(notingErrorOf: account, sceneID: scene))
    }

    @Test("A pause ends when the app closed what the banner paused for")
    func pauseEndsWithItsAlert() {
        banner.startPause(account: account, generation: 1, presenting: UIViewController(), sceneID: scene)

        #expect(!banner.isPaused(notingErrorOf: account, sceneID: scene))
    }

    @Test("A pause left by another account doesn't replace the active account's")
    func pauseIsPerAccount() {
        banner.startPause(account: "bob https://cloud.example.com", generation: 1, presenting: UIViewController(), sceneID: scene)
        banner.startPause(account: account, generation: 1, sceneID: scene)

        #expect(banner.endPause(generation: 2, sceneID: scene) == account)
    }
}
