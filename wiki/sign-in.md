---
type: Integration guide
title: Institutional sign-in
description: Browser registration request, native login implementations and verification steps.
---
# Institutional sign-in

Use **Sign in to UCloud**. Check the displayed host before continuing through WAYF, institutional SSO and any required verification. Complete the institution's own challenge. Confirm the UCloud identity in the app. Cancel if the account is wrong. The app does not solicit passwords or codes in Flutter. An embedded view may be rejected by an identity provider. Respect that decision and use the portal until a supported browser route is available.

## Native sign-in

| Platform | Login window | Deployment considerations |
| --- | --- | --- |
| macOS | WKWebView | Temporary named profile on macOS 14+. The older ephemeral mode previously encountered a SAML cookie error. Optional Keychain persistence. |
| iOS | WKWebView | Temporary named profile on iOS 17+, nonpersistent on earlier systems. Test the WAYF round trip on a signed device. |
| Android | Android System WebView | Requires MULTI_PROFILE and GET_COOKIE_INFO. Update WebView if the device lacks these capabilities. |
| Linux | WebKitGTK 4.1 | Install the runtime package libwebkit2gtk-4.1-0 on Ubuntu 24.04. Build with libwebkit2gtk-4.1-dev. |
| Windows | WebView2 InPrivate | Requires the Evergreen WebView2 runtime. CMake downloads and verifies the SDK used to link its loader. |

Native bridges use app-specific web sessions and accept only the secure HttpOnly refresh cookie for cloud.sdu.dk. The app exchanges it with UCloud over HTTPS. Temporary profile deletion can finish asynchronously. Mobile and non-Mac desktop builds keep the resulting API session in memory only. Do not copy browser cookies into the app. No login method is available through MCP.

## Proposed support request

**Subject**  Native UCloud client registration for institutional sign-in on cloud.sdu.dk

Dear SDU eScience support,

We are developing DFM-UCloud, a Flutter client for macOS, iOS, Android, Linux and Windows. We want users to authenticate in their system browser through the standard UCloud WAYF, SSO and MFA flow. The application needs a UCloud API session to list projects, monitor jobs and, after explicit review, submit jobs.

Does cloud.sdu.dk support public native clients using the authorization code grant with PKCE S256? If so, could you provide the registration procedure, authorization and token endpoints, permitted scopes, API audience, token format, refresh and revocation policy, and a test environment? We can register separate client IDs per platform. Our desktop callback uses a temporary loopback port on 127.0.0.1. On mobile we can accommodate a registered private URI scheme or verified HTTPS links.

The external CLI login page returned “Unknown service” on production. If public client registration is unavailable, is there an approved device authorization flow or another supported application login mechanism? Please also clarify whether an isolated in-app web session is permitted and what requirements apply to distribution.

Thank you.

## Activation and verification

Send the draft through [UCloud support](https://docs.cloud.sdu.dk/help/troubleshooting.html) after review. The draft has not been sent. No production authorization endpoint or registration is assumed.

The browser option appears only in builds supplying the public Dart defines `UCLOUD_CLIENT_ID`, `UCLOUD_AUTHORIZE_URL` and `UCLOUD_TOKEN_URL`. Supply `UCLOUD_SCOPE` if specified by SDU. Both endpoints must be HTTPS on cloud.sdu.dk. Do not add a client secret. Reconcile the following assumptions with the operator before enabling this in a distributed build.

- Desktop uses `http://127.0.0.1:<ephemeral port>/callback`. The listener is closed after the callback, cancellation or timeout.
- Mobile currently proposes `dk.sdu.ucloudapp:/oauth2redirect`. Confirm authority to register that scheme with SDU. Prefer verified HTTPS links when an approved domain and app signing identities are available.
- Token responses must provide a UCloud API bearer JWT with sub and exp. A refresh token is optional. The token exchange uses standard form encoding and rejects redirects. Browser sessions are memory-only.
- Run `flutter test` and `dart tool/browser_smoke.dart` for fixture and loopback checks. On real devices test login, wrong-account cancellation, back, MFA app switching, process interruption, renewal and sign-out. Verify read access to a known project without submitting any jobs.

See [integration notes](contracts.md#institutional-login-across-platforms) for the development-only CLI gate.
