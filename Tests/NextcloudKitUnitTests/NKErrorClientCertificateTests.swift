// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for classifying client certificate failures against how this process answered the host's challenges.
///
/// Every test uses its own host, since the challenge log is shared by the process.
///
@Suite("NKError client certificate kinds")
struct NKErrorClientCertificateTests {
    private let url = URL(string: "https://\(UUID().uuidString.lowercased()).example.com/status.php")!

    private var host: NKClientCertificateHost {
        NKClientCertificateHost(url: url)!
    }

    private func urlError(_ code: Int) -> NKError {
        let error = NSError(domain: NSURLErrorDomain, code: code, userInfo: [NSURLErrorFailingURLErrorKey: url])

        return NKError(error: AFError.sessionTaskFailed(error: error), afResponse: AFDataResponse<Data>(request: URLRequest(url: url), response: nil, data: nil, metrics: nil, serializationDuration: 0, result: .failure(.sessionTaskFailed(error: error))))
    }

    private func badRequest(body: String) -> NKError {
        let response = HTTPURLResponse(url: url, statusCode: 400, httpVersion: "HTTP/1.1", headerFields: nil)
        let data = Data(body.utf8)
        let dataResponse = AFDataResponse<Data>(request: URLRequest(url: url), response: response, data: data, metrics: nil, serializationDuration: 0, result: .failure(.responseValidationFailed(reason: .unacceptableStatusCode(code: 400))))

        return NKError(error: dataResponse.error, afResponse: dataResponse, responseData: data)
    }

    @Test func certificateErrorsWithoutAChallenge() {
        #expect(urlError(NSURLErrorClientCertificateRequired).kind == .clientCertificateRequired)
        #expect(urlError(NSURLErrorClientCertificateRejected).kind == .clientCertificateRejected)
        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .secureConnection)
        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .serverUnreachable)
        #expect(NKError(errorCode: NSURLErrorClientCertificateRequired).kind == .clientCertificateRequired)
        #expect(NKError(errorCode: NSURLErrorClientCertificateRejected).isClientCertificateError)
    }

    @Test func failuresAfterAChallengeWithoutIdentity() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)

        #expect(urlError(NSURLErrorClientCertificateRequired).kind == .clientCertificateRequired)
        #expect(urlError(NSURLErrorClientCertificateRejected).kind == .clientCertificateRequired)
        #expect(urlError(NSURLErrorCancelled).kind == .cancelled)
    }

    @Test func oneLostConnectionIsTheNetwork() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .serverUnreachable)
        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .secureConnection)

        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .clientCertificateRequired)
        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .clientCertificateRequired)
    }

    @Test func aResponseStartsTheCountAgain() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")
        NKClientCertificateChallengeLog.shared.recordResponse(url: url, statusCode: 200)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)

        #expect(NKClientCertificateChallengeLog.shared.state(for: url)?.challengesSinceResponse == 1)
    }

    @Test func hostRequestedClientCertificate() {
        #expect(urlError(NSURLErrorNetworkConnectionLost).hostRequestedClientCertificate == false)

        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)

        #expect(urlError(NSURLErrorNetworkConnectionLost).hostRequestedClientCertificate)
        #expect(NKError(errorCode: 403).hostRequestedClientCertificate == false)
    }

    @Test func hostThatAnsweredWithoutIdentityDoesNotRequireOne() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)
        NKClientCertificateChallengeLog.shared.recordResponse(url: url, statusCode: 400)

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .clientCertificateRequired)

        NKClientCertificateChallengeLog.shared.recordResponse(url: url, statusCode: 200)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: nil)

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .serverUnreachable)
        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .secureConnection)
    }

    @Test func missingCertificateAfterSendingOneIsForbidden() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")

        #expect(urlError(NSURLErrorClientCertificateRequired).kind == .forbidden)
        #expect(urlError(NSURLErrorClientCertificateRequired).errorCode == 403)
        #expect(urlError(NSURLErrorClientCertificateRejected).kind == .clientCertificateRejected)
    }

    @Test func repeatedLossAfterSendingACertificateIsARejection() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .serverUnreachable)
        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .secureConnection)

        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .clientCertificateRejected)
        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .clientCertificateRejected)
    }

    @Test func hostThatAcceptedTheCertificateJustLostTheConnection() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")
        NKClientCertificateChallengeLog.shared.recordResponse(url: url, statusCode: 403)

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .clientCertificateRejected)

        NKClientCertificateChallengeLog.shared.recordResponse(url: url, statusCode: 200)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .serverUnreachable)
        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .secureConnection)
    }

    @Test func anotherCertificateHasNotBeenAcceptedYet() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")
        NKClientCertificateChallengeLog.shared.recordResponse(url: url, statusCode: 200)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "a")
        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "b")

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .serverUnreachable)

        NKClientCertificateChallengeLog.shared.recordChallenge(host: host, presentedFingerprint: "b")

        #expect(urlError(NSURLErrorNetworkConnectionLost).kind == .clientCertificateRejected)
    }

    @Test func nginxPagesForCertificates() {
        #expect(badRequest(body: "<html><head><title>400 No required SSL certificate was sent</title></head></html>").kind == .clientCertificateRequired)
        #expect(badRequest(body: "<html><head><title>400 The SSL certificate error</title></head></html>").kind == .clientCertificateRejected)
        #expect(badRequest(body: "<html><head><title>400 Bad Request</title></head></html>").kind == .unknown)
    }

    @Test func hostsAreScopedByPort() {
        NKClientCertificateChallengeLog.shared.recordChallenge(host: NKClientCertificateHost(host: host.host, port: 8443), presentedFingerprint: nil)
        NKClientCertificateChallengeLog.shared.recordChallenge(host: NKClientCertificateHost(host: host.host, port: 8443), presentedFingerprint: nil)

        #expect(urlError(NSURLErrorSecureConnectionFailed).kind == .secureConnection)
    }

    @Test func failingURLIsTheURLThatFailed() {
        #expect(urlError(NSURLErrorClientCertificateRequired).failingURL == url)
        #expect(badRequest(body: "No required SSL certificate was sent").failingURL == url)
        #expect(NKError(errorCode: NSURLErrorClientCertificateRequired).failingURL == nil)
    }
}
