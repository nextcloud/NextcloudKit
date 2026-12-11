// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftyXMLParser

public struct NKTag: Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let color: String?
    /// How many of the user's files carry the tag. Only answered by `systemtags-assigned` listings.
    public let filesAssigned: Int?
    /// The file id of one file carrying the tag, usable as a cover. Only answered by `systemtags-assigned` listings.
    public let referenceFileId: String?

    public init(id: String, name: String, color: String?, filesAssigned: Int? = nil, referenceFileId: String? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.filesAssigned = filesAssigned
        self.referenceFileId = referenceFileId
    }

    static func parse(xmlData: Data) -> [NKTag] {
        let xml = XML.parse(xmlData)
        let responses = xml["d:multistatus", "d:response"]
        var tags: [NKTag] = []

        for response in responses {
            // Properties the server lacks come in a second propstat with status 404, so read the one with 200.
            guard let propstat = response["d:propstat"].first(where: { ($0["d:status"].element?.text ?? "").contains("200") }) else {
                continue
            }
            // A listing leads with the collection itself, whose properties are answered empty.
            guard let id = propstat["d:prop", "oc:id"].text, !id.isEmpty,
                  let name = propstat["d:prop", "oc:display-name"].text else {
                continue
            }

            let color = normalizedColor(propstat["d:prop", "nc:color"].text)
            let filesAssigned = propstat["d:prop", "nc:files-assigned"].int
            let referenceFileId = propstat["d:prop", "nc:reference-fileid"].text.flatMap { $0.isEmpty ? nil : $0 }

            tags.append(NKTag(id: id, name: name, color: color, filesAssigned: filesAssigned, referenceFileId: referenceFileId))
        }

        return tags
    }

    static func parse(systemTagElements: XML.Accessor) -> [NKTag] {
        var tags: [NKTag] = []

        for element in systemTagElements {
            guard let name = element.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else {
                continue
            }

            let id = element.attributes["oc:id"] ?? ""
            let color = normalizedColor(element.attributes["nc:color"])
            tags.append(NKTag(id: id, name: name, color: color))
        }

        return tags
    }

    private static func normalizedColor(_ rawValue: String?) -> String? {
        guard let rawValue, !rawValue.isEmpty else {
            return nil
        }
        return rawValue.hasPrefix("#") ? rawValue : "#\(rawValue)"
    }
}
