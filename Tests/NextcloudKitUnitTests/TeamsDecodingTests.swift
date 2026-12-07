// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

@Suite("Teams decoding")
struct TeamsDecodingTests {
    private func decode<T: Decodable>(_ type: T.Type, data json: String) throws -> T {
        let envelope = """
        {"ocs": {"meta": {"status": "ok", "statuscode": 200}, "data": \(json)}}
        """

        return try JSONDecoder().decode(NKOCSWrapper<T>.self, from: Data(envelope.utf8)).ocs.data
    }

    @Test("Decodes a team with its initiator and ignores unknown keys")
    func decodesTeamWithInitiator() throws {
        let team = try decode(NKTeam.self, data: """
        {
          "id": "abc123",
          "name": "design",
          "displayName": "Design",
          "sanitizedName": "design",
          "description": "Design team",
          "population": 3,
          "config": 0,
          "url": "/apps/contacts/circle/abc123",
          "initiator": {
            "singleId": "u1",
            "userId": "alice",
            "displayName": "Alice",
            "userType": 1,
            "level": 9,
            "status": "Member"
          }
        }
        """)

        #expect(team.id == "abc123")
        #expect(team.displayName == "Design")
        #expect(team.description == "Design team")
        #expect(team.population == 3)
        #expect(team.url == "/apps/contacts/circle/abc123")
        #expect(team.initiator?.userId == "alice")
        #expect(team.initiator?.type == .user)
        #expect(team.isMember)
        #expect(team.role == .owner)
    }

    @Test("Null initiator and missing optional keys fall back to defaults")
    func decodesTeamWithDefaults() throws {
        let team = try decode(NKTeam.self, data: """
        {"id": "abc123", "name": "design", "initiator": null}
        """)

        #expect(team.displayName == "design")
        #expect(team.description.isEmpty)
        #expect(team.population == 0)
        #expect(team.url.isEmpty)
        #expect(team.initiator == nil)
        #expect(!team.isMember)
        #expect(!team.isInvitation)
        #expect(!team.isPendingRequest)
        #expect(team.role == nil)
    }

    @Test("Member with only a singleId decodes with defaults")
    func decodesMemberWithDefaults() throws {
        let members = try decode([NKTeamMember].self, data: """
        [{"singleId": "u2"}]
        """)

        let member = try #require(members.first)

        #expect(member.userId == nil)
        #expect(member.displayName.isEmpty)
        #expect(member.userType == 0)
        #expect(member.type == nil)
        #expect(member.level == 0)
        #expect(member.memberStatus == nil)
        #expect(member.isPending)
    }

    @Test("Invitations and requests are not memberships", arguments: [
        ("Invited", true, false),
        ("Requesting", false, true)
    ])
    func pendingMemberships(status: String, isInvitation: Bool, isPendingRequest: Bool) {
        let team = NKTeam(id: "t", name: "t", displayName: "t", initiator: NKTeamMember(singleId: "u", level: 1, status: status))

        #expect(team.isInvitation == isInvitation)
        #expect(team.isPendingRequest == isPendingRequest)
        #expect(!team.isMember)
        #expect(team.role == nil)
        #expect(team.initiator?.isPending == true)
    }

    @Test("Levels map to roles", arguments: [
        (0, NKTeamRole.member, false),
        (1, .member, false),
        (4, .moderator, true),
        (8, .admin, true),
        (9, .owner, true)
    ])
    func levelsMapToRoles(level: Int, role: NKTeamRole, isManager: Bool) {
        let member = NKTeamMember(singleId: "u", level: level)

        #expect(member.role == role)
        #expect(member.role.isManager == isManager)
        #expect(member.isPending == (level == 0))
    }

    @Test("Share types map to member types", arguments: [
        (0, NKTeamMemberType?.some(.user)),
        (1, .group),
        (4, .mail),
        (7, .circle),
        (3, nil),
        (6, nil),
        (99, nil)
    ])
    func shareTypesMapToMemberTypes(shareType: Int, memberType: NKTeamMemberType?) {
        #expect(NKTeamMemberType(shareType: shareType) == memberType)
    }

    @Test("Decodes resources from all known providers with string or numeric ids")
    func decodesResources() throws {
        let resources = try decode([NKTeamResource].self, data: """
        [
          {"id": "42", "label": "Design", "url": "/f/42", "iconSvg": "<svg/>",
           "provider": {"id": "files", "name": "Files", "icon": "icon-files"}},
          {"id": 7, "label": "Design", "url": "/apps/files/?dir=/Design",
           "provider": {"id": "groupfolders", "name": "Team folder"}},
          {"id": "abcd1234", "label": "Design chat", "url": "/call/abcd1234", "iconURL": "https://example.com/a.png",
           "provider": {"id": "talk", "name": "Talk"}},
          {"id": 12, "label": "Roadmap", "url": "/apps/deck/board/12", "iconEmoji": null,
           "provider": {"id": "deck", "name": "Deck"}},
          {"id": 3, "label": "Handbook", "url": "/apps/collectives/Handbook", "iconEmoji": "📘",
           "provider": {"id": "collectives", "name": "Collectives"}}
        ]
        """)

        #expect(resources.map(\.id) == ["42", "7", "abcd1234", "12", "3"])
        #expect(resources.map(\.provider.kind) == [.files, .teamFolder, .talk, .deck, .collectives])
        #expect(resources[0].iconSvg == "<svg/>")
        #expect(resources[0].provider.icon == "icon-files")
        #expect(resources[1].provider.icon == nil)
        #expect(resources[2].iconURL == "https://example.com/a.png")
        #expect(resources[3].iconEmoji == nil)
        #expect(resources[4].iconEmoji == "📘")
    }

    @Test("Unknown providers decode without a kind")
    func unknownProvider() throws {
        let resource = try decode(NKTeamResource.self, data: """
        {"id": "1", "label": "Event", "url": "/x", "provider": {"id": "calendar", "name": "Calendar"}}
        """)

        #expect(resource.provider.kind == nil)
    }
}
