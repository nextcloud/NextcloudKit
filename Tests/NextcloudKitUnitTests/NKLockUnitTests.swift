// SPDX-FileCopyrightText: 2026 Nextcloud GmbH and Nextcloud contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

@Suite("NKLock parsing")
struct NKLockUnitTests {
    @Test(arguments: ["files_lock/token", "opaquelocktoken:files_lock/token"])
    func formatsDAVLockToken(token: String) {
        #expect(NKLock.davTokenHeaderValue(token) == "<opaquelocktoken:files_lock/token>")
    }

    @Test(arguments: [nil, "", "opaquelocktoken:", "a b", "a\r\nb", "<token>", "(token)"] as [String?])
    func rejectsInvalidDAVLockToken(token: String?) {
        #expect(NKLock.davTokenHeaderValue(token) == nil)
    }

    private func makeLockData(etagElement: String = "") -> Data {
        let xml = """
        <?xml version="1.0"?>
        <d:prop xmlns:d="DAV:" xmlns:nc="http://nextcloud.org/ns">
            <nc:lock>1</nc:lock>
            <nc:lock-owner>user-id</nc:lock-owner>
            <nc:lock-owner-editor>text</nc:lock-owner-editor>
            <nc:lock-owner-type>\(NKLockType.token.rawValue)</nc:lock-owner-type>
            <nc:lock-owner-displayname>User Name</nc:lock-owner-displayname>
            <nc:lock-time>1</nc:lock-time>
            <nc:lock-timeout>60</nc:lock-timeout>
            <nc:lock-token>files_lock/test-token</nc:lock-token>
            \(etagElement)
        </d:prop>
        """

        return Data(xml.utf8)
    }

    private func makeUnlockData(etagElement: String = "") -> Data {
        let xml = """
        <?xml version="1.0"?>
        <d:prop xmlns:d="DAV:" xmlns:nc="http://nextcloud.org/ns">
            <nc:lock>0</nc:lock>
            \(etagElement)
        </d:prop>
        """

        return Data(xml.utf8)
    }

    @Test("Parses quoted ETag from LOCK response")
    func parsesQuotedETag() {
        let lock = NKLock(data: makeLockData(etagElement: "<d:getetag>\"etag-after-lock\"</d:getetag>"))

        #expect(lock != nil)
        #expect(lock?.token == "files_lock/test-token")
        #expect(lock?.etag == "etag-after-lock")
    }

    @Test("Missing ETag keeps lock parsing valid")
    func missingETagDoesNotFailParsing() {
        let lock = NKLock(data: makeLockData())

        #expect(lock != nil)
        #expect(lock?.etag == nil)
    }

    @Test("Unquoted ETag is preserved")
    func preservesUnquotedETag() {
        let lock = NKLock(data: makeLockData(etagElement: "<d:getetag>etag-after-lock</d:getetag>"))

        #expect(lock != nil)
        #expect(lock?.etag == "etag-after-lock")
    }

    @Test("LOCK result includes the lock and ETag")
    func lockResultIncludesLockAndETag() {
        let result = NKLockOperationResult(data: makeLockData(etagElement: "<d:getetag>etag-b</d:getetag>"))

        #expect(result.lock != nil)
        #expect(result.etag == "etag-b")
        #expect(result.lock?.etag == result.etag)
    }

    @Test("UNLOCK result retains ETag without a lock")
    func unlockResultRetainsETag() {
        let result = NKLockOperationResult(data: makeUnlockData(etagElement: "<d:getetag>etag-c</d:getetag>"))

        #expect(result.lock == nil)
        #expect(result.etag == "etag-c")
    }

    @Test("Unlocked response without ETag has no result values")
    func unlockResultWithoutETagHasNoValues() {
        let result = NKLockOperationResult(data: makeUnlockData())

        #expect(result.lock == nil)
        #expect(result.etag == nil)
    }

    @Test("Empty response result has no values")
    func emptyResponseResultHasNoValues() {
        let result = NKLockOperationResult()

        #expect(result.lock == nil)
        #expect(result.etag == nil)
    }

    @Test("Result normalizes quoted ETags")
    func resultNormalizesQuotedETag() {
        let result = NKLockOperationResult(data: makeUnlockData(etagElement: "<d:getetag>\"etag-c\"</d:getetag>"))

        #expect(result.etag == "etag-c")
    }
}
