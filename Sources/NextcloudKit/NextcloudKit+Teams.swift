// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Alamofire

/// Endpoints for Teams (the Circles app), team resources and the Collectives folder.
public extension NextcloudKit {
    // MARK: - Teams

    /// `GET /circles` — teams the current user can see; `initiator` is their own membership.
    func getTeams(account: String,
                  options: NKRequestOptions = NKRequestOptions(),
                  taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, teams: [NKTeam]?, responseData: AFDataResponse<Data>?, error: NKError) {
        let response = await teamsRequest(endpoint: "ocs/v2.php/apps/circles/circles",
                                          method: .get,
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        let result = decodeOCS([NKTeam].self, response: response)

        return (account, result.value, response, result.error)
    }

    /// `POST /circles` — creates a team, optionally with a team folder.
    func createTeam(name: String,
                    createTeamFolder: Bool = true,
                    account: String,
                    options: NKRequestOptions = NKRequestOptions(),
                    taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, team: NKTeam?, responseData: AFDataResponse<Data>?, error: NKError) {
        let response = await teamsRequest(endpoint: "ocs/v2.php/apps/circles/circles",
                                          method: .post,
                                          body: ["name": name, "createTeamFolder": createTeamFolder],
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        let result = decodeOCS(NKTeam.self, response: response)

        return (account, result.value, response, result.error)
    }

    // MARK: - Members

    /// `GET /circles/{id}/members` — members of a team.
    func getTeamMembers(teamId: String,
                        account: String,
                        options: NKRequestOptions = NKRequestOptions(),
                        taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, members: [NKTeamMember]?, responseData: AFDataResponse<Data>?, error: NKError) {
        guard let encodedId = teamId.urlEncoded else {
            return (account, nil, nil, .urlError)
        }

        let response = await teamsRequest(endpoint: "ocs/v2.php/apps/circles/circles/\(encodedId)/members",
                                          method: .get,
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        let result = decodeOCS([NKTeamMember].self, response: response)

        return (account, result.value, response, result.error)
    }

    /// `POST /circles/{id}/members/multi` — adds users, groups, email addresses or teams.
    func addTeamMembers(teamId: String,
                        members: [NKTeamNewMember],
                        account: String,
                        options: NKRequestOptions = NKRequestOptions(),
                        taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, responseData: AFDataResponse<Data>?, error: NKError) {
        guard let encodedId = teamId.urlEncoded else {
            return (account, nil, .urlError)
        }

        let body: [String: Any] = ["members": members.map { ["id": $0.id, "type": $0.type.rawValue] }]

        let response = await teamsRequest(endpoint: "ocs/v2.php/apps/circles/circles/\(encodedId)/members/multi",
                                          method: .post,
                                          body: body,
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        return (account, response, decodeOCSStatus(response: response))
    }

    // MARK: - Invitations

    /// `PUT /circles/{id}/join` to accept, `PUT /circles/{id}/leave` to decline.
    func respondToTeamInvitation(teamId: String,
                                 accept: Bool,
                                 account: String,
                                 options: NKRequestOptions = NKRequestOptions(),
                                 taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, responseData: AFDataResponse<Data>?, error: NKError) {
        guard let encodedId = teamId.urlEncoded else {
            return (account, nil, .urlError)
        }

        let action = accept ? "join" : "leave"

        let response = await teamsRequest(endpoint: "ocs/v2.php/apps/circles/circles/\(encodedId)/\(action)",
                                          method: .put,
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        return (account, response, decodeOCSStatus(response: response))
    }

    // MARK: - Resources

    /// `GET /teams/{id}/resources` — items shared with a team (NC29+).
    func getTeamResources(teamId: String,
                          account: String,
                          options: NKRequestOptions = NKRequestOptions(),
                          taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, resources: [NKTeamResource]?, responseData: AFDataResponse<Data>?, error: NKError) {
        guard let encodedId = teamId.urlEncoded else {
            return (account, nil, nil, .urlError)
        }

        let response = await teamsRequest(endpoint: "ocs/v2.php/teams/\(encodedId)/resources",
                                          method: .get,
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        let result = decodeOCS(TeamResourcesEnvelope.self, response: response)

        return (account, result.value?.resources, response, result.error)
    }

    /// `GET /apps/collectives/api/v1.0/settings/user/user_folder` — the user's Collectives folder path.
    func getCollectivesUserFolder(account: String,
                                  options: NKRequestOptions = NKRequestOptions(),
                                  taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, path: String?, responseData: AFDataResponse<Data>?, error: NKError) {
        let response = await teamsRequest(endpoint: "ocs/v2.php/apps/collectives/api/v1.0/settings/user/user_folder",
                                          method: .get,
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        let result = decodeOCS(CollectivesUserFolderEnvelope.self, response: response)

        return (account, result.value?.userFolder, response, result.error)
    }

    /// `GET /circles/{id}/avatar` — the team's avatar image (NC34+).
    func downloadTeamAvatar(teamId: String,
                            account: String,
                            options: NKRequestOptions = NKRequestOptions(),
                            taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void = { _ in }
    ) async -> (account: String, data: Data?, responseData: AFDataResponse<Data>?, error: NKError) {
        guard let encodedId = teamId.urlEncoded else {
            return (account, nil, nil, .urlError)
        }

        let response = await teamsRequest(endpoint: "ocs/v2.php/apps/circles/circles/\(encodedId)/avatar",
                                          method: .get,
                                          accept: "image/*",
                                          account: account,
                                          options: options,
                                          taskHandler: taskHandler)

        guard let response else {
            return (account, nil, nil, .urlError)
        }

        switch response.result {
        case .failure(let error):
            return (account, nil, response, NKError(error: error, afResponse: response, responseData: response.data))
        case .success(let data):
            return (account, data, response, .success)
        }
    }

    // MARK: - Helpers

    /// Sends a Teams request; `nil` when the account, URL or body is invalid.
    private func teamsRequest(endpoint: String,
                              method: HTTPMethod,
                              body: [String: Any]? = nil,
                              accept: String? = nil,
                              account: String,
                              options: NKRequestOptions,
                              taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void
    ) async -> AFDataResponse<Data>? {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let url = nkCommonInstance.createStandardUrl(serverUrl: nkSession.urlBase, endpoint: endpoint),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options, contentType: body == nil ? nil : "application/json", accept: accept),
              var urlRequest = try? URLRequest(url: url, method: method, headers: headers) else {
            return nil
        }

        if let body {
            guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }

            urlRequest.httpBody = httpBody
        }

        return await nkSession.sessionData
            .request(urlRequest, interceptor: NKInterceptor(nkCommonInstance: nkCommonInstance))
            .validate(statusCode: 200..<300)
            .onURLSessionTaskCreation { task in
                task.taskDescription = options.taskDescription
                taskHandler(task)
            }
            .serializingData()
            .response
    }

    private struct TeamResourcesEnvelope: Decodable {
        let resources: [NKTeamResource]
    }

    private struct CollectivesUserFolderEnvelope: Decodable {
        let userFolder: String

        enum CodingKeys: String, CodingKey {
            case userFolder = "user_folder"
        }
    }
}
