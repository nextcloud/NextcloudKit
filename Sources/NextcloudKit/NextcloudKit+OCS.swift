// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Alamofire

extension NextcloudKit {
    /// Decodes `ocs.data`, mapping transport failures and non-2xx OCS status codes to `NKError`.
    func decodeOCS<T: Decodable>(_ type: T.Type, response: AFDataResponse<Data>?) -> (value: T?, error: NKError) {
        guard let response else {
            return (nil, .urlError)
        }

        switch response.result {
        case .failure(let error):
            return (nil, NKError(error: error, afResponse: response, responseData: response.data))
        case .success(let data):
            do {
                let wrap = try JSONDecoder().decode(NKOCSWrapper<T>.self, from: data)

                guard 200..<300 ~= wrap.ocs.meta.statuscode else {
                    return (nil, NKError(statusCode: wrap.ocs.meta.statuscode, fallbackDescription: wrap.ocs.meta.message ?? "", responseData: data))
                }

                return (wrap.ocs.data, .success)
            } catch {
                return (nil, NKError(error: error, responseData: data))
            }
        }
    }

    /// Checks the OCS status of a response whose data is not needed.
    func decodeOCSStatus(response: AFDataResponse<Data>?) -> NKError {
        guard let response else {
            return .urlError
        }

        switch response.result {
        case .failure(let error):
            return NKError(error: error, afResponse: response, responseData: response.data)
        case .success(let data):
            do {
                let meta = try JSONDecoder().decode(OCSMetaEnvelope.self, from: data).ocs.meta

                guard 200..<300 ~= meta.statuscode else {
                    return NKError(statusCode: meta.statuscode, fallbackDescription: meta.message ?? "", responseData: data)
                }

                return .success
            } catch {
                return NKError(error: error, responseData: data)
            }
        }
    }

    private struct OCSMetaEnvelope: Decodable {
        struct Inner: Decodable {
            let meta: NKOCSMeta
        }

        let ocs: Inner
    }
}
