// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// Reads the issuer, subject and expiry from a DER-encoded X.509 certificate, which iOS has no public API for.
///
struct NKCertificateDERReader {
    /// The issuer's `Name`, DER-encoded as in TLS `CertificateRequest` messages.
    let issuer: Data

    /// The subject's `Name`, DER-encoded.
    let subject: Data

    let notValidAfter: Date?

    init?(der: Data) {
        let bytes = [UInt8](der)

        guard let certificate = Self.element(in: bytes, at: 0), certificate.tag == 0x30,
              let tbs = Self.element(in: bytes, at: certificate.contentStart), tbs.tag == 0x30 else {
            return nil
        }

        var fields = Self.children(in: bytes, of: tbs)

        // The explicit version is optional.
        if fields.first?.tag == 0xA0 {
            fields.removeFirst()
        }

        // serialNumber, signature, issuer, validity, subject
        guard fields.count >= 5, fields[2].tag == 0x30, fields[3].tag == 0x30, fields[4].tag == 0x30 else {
            return nil
        }

        issuer = Data(bytes[fields[2].start..<fields[2].end])
        subject = Data(bytes[fields[4].start..<fields[4].end])

        let validity = Self.children(in: bytes, of: fields[3])
        notValidAfter = validity.count == 2 ? Self.date(in: bytes, element: validity[1]) : nil
    }

    // MARK: - Names

    ///
    /// A readable form of a DER-encoded `Name`: its common name, else its organization or unit.
    ///
    static func summary(ofName name: Data) -> String? {
        let bytes = [UInt8](name)

        // The last byte of the object identifiers 2.5.4.3, 2.5.4.10 and 2.5.4.11, whose value follows them.
        for type: UInt8 in [0x03, 0x0A, 0x0B] {
            guard let identifier = name.range(of: Data([0x06, 0x03, 0x55, 0x04, type]), options: .backwards),
                  let value = element(in: bytes, at: identifier.upperBound) else {
                continue
            }

            let content = Data(bytes[value.contentStart..<value.end])

            // BMPString
            if value.tag == 0x1E {
                return String(data: content, encoding: .utf16BigEndian)
            }

            return String(data: content, encoding: .utf8) ?? String(data: content, encoding: .isoLatin1)
        }

        return nil
    }

    // MARK: - TLV

    struct Element {
        let tag: UInt8
        let start: Int
        let contentStart: Int
        let end: Int
    }

    static func element(in bytes: [UInt8], at offset: Int) -> Element? {
        guard offset + 2 <= bytes.count else { return nil }

        let tag = bytes[offset]
        let first = Int(bytes[offset + 1])
        var length = 0
        var contentStart = offset + 2

        if first < 0x80 {
            length = first
        } else {
            let count = first & 0x7F

            guard count > 0, count <= 4, offset + 2 + count <= bytes.count else { return nil }

            for index in 0..<count {
                length = (length << 8) | Int(bytes[offset + 2 + index])
            }

            contentStart += count
        }

        let end = contentStart + length

        guard end <= bytes.count else { return nil }

        return Element(tag: tag, start: offset, contentStart: contentStart, end: end)
    }

    static func children(in bytes: [UInt8], of parent: Element) -> [Element] {
        var result: [Element] = []
        var offset = parent.contentStart

        while offset < parent.end, let child = element(in: bytes, at: offset), child.end <= parent.end {
            result.append(child)
            offset = child.end
        }

        return result
    }

    ///
    /// Parses `UTCTime` (`YYMMDDHHMMSSZ`) and `GeneralizedTime` (`YYYYMMDDHHMMSSZ`).
    ///
    private static func date(in bytes: [UInt8], element: Element) -> Date? {
        guard let text = String(bytes: bytes[element.contentStart..<element.end], encoding: .ascii) else { return nil }

        let digits = text.prefix { $0.isNumber }
        let yearLength: Int

        switch element.tag {
        case 0x17:
            yearLength = 2
        case 0x18:
            yearLength = 4
        default:
            return nil
        }

        guard digits.count >= yearLength + 8 else { return nil }

        let numbers = Array(digits)

        func number(_ start: Int, _ length: Int) -> Int? {
            guard start + length <= numbers.count else { return nil }

            return Int(String(numbers[start..<start + length]))
        }

        guard var year = number(0, yearLength),
              let month = number(yearLength, 2),
              let day = number(yearLength + 2, 2),
              let hour = number(yearLength + 4, 2),
              let minute = number(yearLength + 6, 2) else {
            return nil
        }

        if yearLength == 2 {
            year += year >= 50 ? 1900 : 2000
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current

        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: number(yearLength + 8, 2) ?? 0)

        return calendar.date(from: components)
    }
}
