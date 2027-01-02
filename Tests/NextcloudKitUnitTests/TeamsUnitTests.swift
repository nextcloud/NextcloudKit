// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

/// Each test replies on its own host, so the suite can run in parallel.
@Suite("Teams requests")
struct TeamsUnitTests {
    private let emptyOCS = #"{"ocs": {"meta": {"status": "ok", "statuscode": 200}, "data": []}}"#

    @Test("getTeams decodes teams")
    func getTeamsDecodesTeams() async throws {
        let json = """
        {"ocs": {"meta": {"status": "ok", "statuscode": 200}, "data": [
            {"id": "t1", "name": "design", "displayName": "Design", "population": 2,
             "initiator": {"singleId": "u1", "userId": "alice", "userType": 1, "level": 8, "status": "Member"}},
            {"id": "t2", "name": "ops", "displayName": "Ops", "initiator": null}
        ]}}
        """

        let result = try await withStub(json: json) { kit, account in
            await kit.getTeams(account: account)
        }

        #expect(result.error == .success)
        #expect(result.teams?.map(\.id) == ["t1", "t2"])
        #expect(result.teams?.first?.role == .admin)
        #expect(result.teams?.last?.initiator == nil)
        #expect(result.responseData?.request?.httpMethod == "GET")
        #expect(result.responseData?.request?.url?.path == "/ocs/v2.php/apps/circles/circles")
    }

    @Test("An OCS failure status is returned as an error")
    func getTeamsWithOCSFailure() async throws {
        let json = #"{"ocs": {"meta": {"status": "failure", "statuscode": 403, "message": "Forbidden"}, "data": []}}"#

        let result = try await withStub(json: json) { kit, account in
            await kit.getTeams(account: account)
        }

        #expect(result.teams == nil)
        #expect(result.error.errorCode == 403)
    }

    @Test("createTeam posts the name and team folder flag")
    func createTeamPostsBody() async throws {
        let json = #"{"ocs": {"meta": {"status": "ok", "statuscode": 200}, "data": {"id": "t1", "name": "Design"}}}"#

        let result = try await withStub(json: json) { kit, account in
            await kit.createTeam(name: "Design", account: account)
        }

        let request = try #require(result.responseData?.request)
        let body = try jsonBody(of: request)

        #expect(result.team?.id == "t1")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/ocs/v2.php/apps/circles/circles")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(body["name"] as? String == "Design")
        #expect(body["createTeamFolder"] as? Bool == true)
    }

    @Test("getTeamMembers percent-encodes the team id")
    func getTeamMembersEncodesTeamId() async throws {
        let json = #"{"ocs": {"meta": {"status": "ok", "statuscode": 200}, "data": [{"singleId": "u1", "level": 1, "status": "Member"}]}}"#

        let result = try await withStub(json: json) { kit, account in
            await kit.getTeamMembers(teamId: "a b", account: account)
        }

        #expect(result.members?.map(\.singleId) == ["u1"])
        #expect(result.responseData?.request?.httpMethod == "GET")
        #expect(result.responseData?.request?.url?.absoluteString.hasSuffix("/ocs/v2.php/apps/circles/circles/a%20b/members") == true)
    }

    @Test("addTeamMembers posts ids with Circles member types")
    func addTeamMembersPostsMembers() async throws {
        let members = [
            NKTeamNewMember(id: "bob", type: .user),
            NKTeamNewMember(id: "staff", type: .group),
            NKTeamNewMember(id: "carol@example.com", type: .mail),
            NKTeamNewMember(id: "t9", type: .circle)
        ]

        let result = try await withStub(json: emptyOCS) { kit, account in
            await kit.addTeamMembers(teamId: "t1", members: members, account: account)
        }

        let request = try #require(result.responseData?.request)
        let sent = try #require(try jsonBody(of: request)["members"] as? [[String: Any]])

        #expect(result.error == .success)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/ocs/v2.php/apps/circles/circles/t1/members/multi")
        #expect(sent.compactMap { $0["id"] as? String } == ["bob", "staff", "carol@example.com", "t9"])
        #expect(sent.compactMap { $0["type"] as? Int } == [1, 2, 4, 16])
    }

    @Test("Answering an invitation joins or leaves with an empty PUT", arguments: [
        (true, "join"),
        (false, "leave")
    ])
    func respondToTeamInvitation(accept: Bool, action: String) async throws {
        let result = try await withStub(json: emptyOCS) { kit, account in
            await kit.respondToTeamInvitation(teamId: "t1", accept: accept, account: account)
        }

        let request = try #require(result.responseData?.request)

        #expect(result.error == .success)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/ocs/v2.php/apps/circles/circles/t1/\(action)")
        #expect(request.httpBody == nil)
    }

    @Test("getTeamResources unwraps the resources list")
    func getTeamResourcesUnwrapsResources() async throws {
        let json = """
        {"ocs": {"meta": {"status": "ok", "statuscode": 200}, "data": {"resources": [
            {"id": 12, "label": "Roadmap", "url": "/apps/deck/board/12", "provider": {"id": "deck", "name": "Deck"}}
        ]}}}
        """

        let result = try await withStub(json: json) { kit, account in
            await kit.getTeamResources(teamId: "t1", account: account)
        }

        #expect(result.error == .success)
        #expect(result.resources?.first?.id == "12")
        #expect(result.resources?.first?.provider.kind == .deck)
        #expect(result.responseData?.request?.url?.path == "/ocs/v2.php/teams/t1/resources")
    }

    @Test("getCollectivesUserFolder returns the folder path")
    func getCollectivesUserFolderReturnsPath() async throws {
        let json = #"{"ocs": {"meta": {"status": "ok", "statuscode": 200}, "data": {"user_folder": "/Collectives"}}}"#

        let result = try await withStub(json: json) { kit, account in
            await kit.getCollectivesUserFolder(account: account)
        }

        #expect(result.path == "/Collectives")
        #expect(result.responseData?.request?.url?.path == "/ocs/v2.php/apps/collectives/api/v1.0/settings/user/user_folder")
    }

    @Test("downloadTeamAvatar returns the image bytes")
    func downloadTeamAvatarReturnsData() async throws {
        let image = Data([0x89, 0x50, 0x4E, 0x47])

        let result = try await withStub(status: 200, data: image) { kit, account in
            await kit.downloadTeamAvatar(teamId: "t1", account: account)
        }

        #expect(result.data == image)
        #expect(result.responseData?.request?.url?.path == "/ocs/v2.php/apps/circles/circles/t1/avatar")
    }

    @Test("downloadTeamAvatar fails when the server has no avatar endpoint")
    func downloadTeamAvatarWhenMissing() async throws {
        let result = try await withStub(status: 404, data: Data()) { kit, account in
            await kit.downloadTeamAvatar(teamId: "t1", account: account)
        }

        #expect(result.data == nil)
        #expect(result.error != .success)
    }

    // MARK: - Helpers

    private func withStub<T>(status: Int = 200,
                             json: String? = nil,
                             data: Data? = nil,
                             _ body: (NextcloudKit, String) async throws -> T) async throws -> T {
        let host = "teams-\(UUID().uuidString.lowercased()).invalid"
        let account = UUID().uuidString

        TestURLProtocol.setReply(status: status, data: data ?? Data((json ?? "").utf8), forHost: host)
        defer { TestURLProtocol.reset(forHost: host) }

        return try await body(NextcloudKit.makeTestKit(account: account, baseURL: "https://\(host)"), account)
    }

    private func jsonBody(of request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)

        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
