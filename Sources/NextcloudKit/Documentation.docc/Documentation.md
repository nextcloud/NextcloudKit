# ``NextcloudKit``

The official Swift library for building apps on top of Nextcloud.

## Overview

NextcloudKit talks to [Nextcloud](https://nextcloud.com) servers: login, files over WebDAV, sharing, search, notifications, the Assistant and more. It powers the official Nextcloud apps for iOS and the Nextcloud Desktop client.

Every API takes an `account` string that names a session you registered with ``NextcloudKit/NextcloudKit/appendSession(account:urlBase:user:userId:password:userAgent:httpMaximumConnectionsPerHost:httpMaximumConnectionsPerHostInDownload:httpMaximumConnectionsPerHostInUpload:groupIdentifier:)``. Results come back with an ``NKError``, which is ``NKError/success`` when the request worked.

For a working example, open the demo app in `Examples/NextcloudKitDemo` of the [repository](https://github.com/nextcloud/NextcloudKit). It logs in with the NextcloudKitUI library and then browses, uploads, downloads and deletes files.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:ClientCertificates>
- ``NextcloudKit/NextcloudKit``
- ``NKSession``
- ``NKError``
- ``NKRequestOptions``

### Files

- ``NKFile``
- ``NKDav``

### Server Features

- ``NKCapabilities``
