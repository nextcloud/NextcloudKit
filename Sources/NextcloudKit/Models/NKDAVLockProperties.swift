// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Nextcloud contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftyXMLParser

/// Explicit scalar values from a DAV response, without the defaults used for file listings.
public final class NKDAVLockProperties: Sendable {
    public let locked: Bool
    public let ocId: String?
    public let owner: String?
    public let ownerType: Int?
    public let token: String?
    /// The value of DAV:getetag, including any surrounding quotes.
    public let etag: String?

    public init(locked: Bool, ocId: String?, owner: String?, ownerType: Int?, token: String?, etag: String?) {
        self.locked = locked
        self.ocId = ocId
        self.owner = owner
        self.ownerType = ownerType
        self.token = token
        self.etag = etag
    }

    convenience init?(properties: XML.Accessor) {
        func value(_ name: String) -> String? {
            guard let node = properties[name].element,
                  node.childElements.isEmpty,
                  node.CDATA == nil,
                  let group = node.parentElement?.parentElement,
                  let status = XML.Accessor(group)["d:status"].text,
                  status.range(of: #"^HTTP/[0-9]+(?:\.[0-9]+)? 200(?: .*)?\z"#, options: .regularExpression) != nil
            else { return nil }
            return node.text
        }

        guard let state = value("nc:lock"), state == "0" || state == "1" else { return nil }
        let ownerType = value("nc:lock-owner-type").flatMap { raw -> Int? in
            guard let type = Int(raw), String(type) == raw else { return nil }
            return type
        }
        self.init(
            locked: state == "1",
            ocId: value("oc:id"),
            owner: value("nc:lock-owner"),
            ownerType: ownerType,
            token: value("nc:lock-token"),
            etag: value("d:getetag")
        )
    }
}
