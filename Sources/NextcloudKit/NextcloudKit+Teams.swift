// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Alamofire

/// Endpoints for Teams (`ocs/v2.php/apps/circles/...`).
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

    // MARK: - Helpers

    /// Sends a Teams request; `nil` when the account, URL or body is invalid.
    private func teamsRequest(endpoint: String,
                              method: HTTPMethod,
                              body: [String: Any]? = nil,
                              account: String,
                              options: NKRequestOptions,
                              taskHandler: @Sendable @escaping (_ task: URLSessionTask) -> Void
    ) async -> AFDataResponse<Data>? {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account),
              let url = nkCommonInstance.createStandardUrl(serverUrl: nkSession.urlBase, endpoint: endpoint),
              let headers = nkCommonInstance.getStandardHeaders(account: account, options: options, contentType: body == nil ? nil : "application/json"),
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
}
