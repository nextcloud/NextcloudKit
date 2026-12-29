// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Security
import Testing
@testable import NextcloudKit

///
/// Tests for ``NKCertificateDERReader`` with the fixture certificates and hand-built DER.
///
@Suite("Certificate DER reader")
struct NKCertificateDERReaderTests {
    private func certificates(_ pkcs12: Data) throws -> (leaf: Data, intermediates: [Data]) {
        let imported = try NKClientIdentityCredential(pkcs12: pkcs12, password: ClientCertificateFixtures.password)

        return (SecCertificateCopyData(imported.certificate) as Data, imported.intermediates.map { SecCertificateCopyData($0) as Data })
    }

    private func tlv(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        precondition(content.count < 0x80)

        return [tag, UInt8(content.count)] + content
    }

    private func name(_ value: [UInt8], tag: UInt8 = 0x0C) -> [UInt8] {
        tlv(0x30, tlv(0x31, tlv(0x30, tlv(0x06, [0x55, 0x04, 0x03]) + tlv(tag, value))))
    }

    /// A certificate whose `TBSCertificate` holds just the fields the reader looks at.
    private func certificate(version: Bool = true, notAfter: [UInt8], subject: [UInt8]) -> Data {
        let validity = tlv(0x30, tlv(0x17, Array("200101000000Z".utf8)) + notAfter)
        let fields = (version ? tlv(0xA0, tlv(0x02, [0x02])) : []) + tlv(0x02, [0x01]) + tlv(0x30, []) + name(Array("Issuer".utf8)) + validity + subject

        return Data(tlv(0x30, tlv(0x30, fields)))
    }

    // MARK: - Certificates

    @Test func readsTheFixtureCertificates() throws {
        let jane = try certificates(ClientCertificateFixtures.intermediate)
        let reader = try #require(NKCertificateDERReader(der: jane.leaf))
        let intermediate = try #require(jane.intermediates.first.flatMap { NKCertificateDERReader(der: $0) })

        #expect(NKCertificateDERReader.summary(ofName: reader.subject) == "Jane Doe")
        #expect(NKCertificateDERReader.summary(ofName: reader.issuer) == "Test Intermediate CA A")
        #expect(intermediate.subject == reader.issuer)
        #expect(NKCertificateDERReader.summary(ofName: intermediate.issuer) == "Test Root CA A")

        let expired = try #require(NKCertificateDERReader(der: certificates(ClientCertificateFixtures.expired).leaf))

        #expect(expired.notValidAfter == Date(timeIntervalSince1970: 1_577_836_800))
    }

    @Test func readsGeneralizedTimeAndBMPStringNames() throws {
        let subject = name([0x00, 0x4A, 0x00, 0x6F, 0x00, 0x73, 0x00, 0xE9], tag: 0x1E)
        let der = certificate(notAfter: tlv(0x18, Array("21260101000000Z".utf8)), subject: subject)
        let reader = try #require(NKCertificateDERReader(der: der))

        #expect(reader.notValidAfter == Date(timeIntervalSince1970: 4_922_899_200))
        #expect(NKCertificateDERReader.summary(ofName: reader.subject) == "José")
        #expect(NKCertificateDERReader.summary(ofName: reader.issuer) == "Issuer")
    }

    @Test func versionIsOptional() throws {
        let der = certificate(version: false, notAfter: tlv(0x17, Array("491231235959Z".utf8)), subject: name(Array("Jane".utf8)))
        let reader = try #require(NKCertificateDERReader(der: der))

        #expect(NKCertificateDERReader.summary(ofName: reader.subject) == "Jane")
        #expect(reader.notValidAfter == Date(timeIntervalSince1970: 2_524_607_999))
    }

    @Test func unknownTimeFormatHasNoExpiry() throws {
        let der = certificate(notAfter: tlv(0x04, Array("491231235959Z".utf8)), subject: name(Array("Jane".utf8)))

        #expect(try #require(NKCertificateDERReader(der: der)).notValidAfter == nil)
    }

    // MARK: - Malformed input

    @Test func everyTruncationIsRejected() throws {
        let der = [UInt8](try certificates(ClientCertificateFixtures.intermediate).leaf)

        for length in 0..<der.count {
            #expect(NKCertificateDERReader(der: Data(der[0..<length])) == nil, "Prefix of \(length) bytes")
        }
    }

    @Test func malformedInputIsRejected() {
        let inputs: [[UInt8]] = [
            [],
            [0x30],
            [0x30, 0x80, 0x00, 0x00],
            [0x30, 0x85, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00],
            [0x30, 0x05, 0x01, 0x02],
            [0x30, 0x82, 0xFF],
            [0x04, 0x02, 0x30, 0x00],
            tlv(0x30, tlv(0x30, tlv(0x02, [0x01]))),
            tlv(0x30, tlv(0x30, tlv(0x02, [0x01]) + tlv(0x30, []) + tlv(0x02, []) + tlv(0x30, []) + tlv(0x30, [])))
        ]

        for input in inputs {
            #expect(NKCertificateDERReader(der: Data(input)) == nil, "\(input)")
            #expect(NKCertificateDERReader.summary(ofName: Data(input)) == nil, "\(input)")
        }
    }

    // MARK: - TLV

    @Test func longFormLengths() throws {
        let short = try #require(NKCertificateDERReader.element(in: [0x04, 0x02, 0xAA, 0xBB], at: 0))
        let oneByte = try #require(NKCertificateDERReader.element(in: [0x04, 0x81, 0x80] + Array(repeating: 0, count: 0x80), at: 0))
        let twoBytes = try #require(NKCertificateDERReader.element(in: [0x04, 0x82, 0x01, 0x00] + Array(repeating: 0, count: 0x100), at: 0))

        #expect((short.contentStart, short.end) == (2, 4))
        #expect((oneByte.contentStart, oneByte.end) == (3, 0x83))
        #expect((twoBytes.contentStart, twoBytes.end) == (4, 0x104))
        #expect(NKCertificateDERReader.element(in: [0x04, 0x82, 0x01, 0x00] + Array(repeating: 0, count: 0xFF), at: 0) == nil)
    }

    @Test func nestedSequences() throws {
        let bytes = tlv(0x30, tlv(0x30, tlv(0x02, [0x01])) + tlv(0x31, []) + tlv(0x30, tlv(0x30, [])))
        let outer = try #require(NKCertificateDERReader.element(in: bytes, at: 0))
        let children = NKCertificateDERReader.children(in: bytes, of: outer)

        #expect(children.map(\.tag) == [0x30, 0x31, 0x30])
        #expect(NKCertificateDERReader.children(in: bytes, of: children[0]).map(\.tag) == [0x02])
        #expect(NKCertificateDERReader.children(in: bytes, of: children[2]).map(\.end) == [outer.end])
    }

    @Test func childRunningPastItsParentIsDropped() throws {
        // The parent claims three bytes, but its child claims four.
        let bytes: [UInt8] = [0x30, 0x03, 0x04, 0x04, 0x00, 0x00, 0x00]
        let parent = try #require(NKCertificateDERReader.element(in: bytes, at: 0))

        #expect(NKCertificateDERReader.children(in: bytes, of: parent).isEmpty)
    }

    @Test func splitStopsAtTrailingGarbage() throws {
        let jane = try certificates(ClientCertificateFixtures.intermediate)
        let john = try certificates(ClientCertificateFixtures.root).leaf
        var chain = jane.leaf + john

        #expect(NKCertificateDERReader.split(chain) == [jane.leaf, john])

        chain.append(contentsOf: [0x30, 0x10, 0x00])

        #expect(NKCertificateDERReader.split(chain) == [jane.leaf, john])
        #expect(NKCertificateDERReader.split(Data()).isEmpty)
    }
}
