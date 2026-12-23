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

Native bridges use app-specific web sessions and accept only the secure HttpOnly refresh cookie for cloud.sdu.dk. The app exchanges it with UCloud over HTTPS. Temporary profile deletion can finish asynchronously. On all five platforms, **Keep me signed in** opts into local storage of the institutional refresh credential. Do not copy browser cookies into the app. No login method is available through MCP.

## Microsoft Edge on iOS

Select **Microsoft Edge** under **Sign-in browser**, then tap **Sign in to UCloud**. Without registered browser callbacks the app opens workspace token setup in Edge. Complete institutional login in Edge, then enter the token in the app. If saved tokens exist, the app shows them first. Use **Open token setup in Edge** to add another workspace.

Registered builds also offer **Sign in with Microsoft Edge**. This explicitly opens [Edge for iOS](https://learn.microsoft.com/en-us/intune/app-management/configuration/configure-edge-ios-android) using `microsoft-edge-https`. The app holds the verifier in memory and accepts a matching callback only during the five-minute attempt. A cold start requires a fresh attempt. No cookies are imported. Test on a managed iPhone with the institutional Edge profile. Verify HTTPS at the destination, MFA, callback policy, identity confirmation, cancellation and process termination. The Swift fixture in `tool/edge_smoke.swift` checks URL construction and callback validation only.

On 2026-12-18 both root discovery paths on cloud.sdu.dk (`/.well-known/oauth-authorization-server` and `/.well-known/openid-configuration`) returned HTTP 404. Upstream [OIDC code](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/core2/pkg/foundation/auth_oidc.go) exchanges an upstream identity provider code on behalf of UCloud. The [external service list](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Login/ExternalLogin.tsx) contains only the [development-only CLI](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/frontend-web/webclient/app/Features/index.ts). No public native-client grant or self-registration was found. A separate production issuer remains possible.

## Existing UCloud platform tokens

A review of upstream `490faeb63f` on 2026-12-18 found no automatic Edge-to-app session handoff. The [session service](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/core2/pkg/foundation/auth_sessions.go#L166-L256) restricts external CLI login on the server as well as in the UI. Web login stores the refresh credential in an HttpOnly cookie and strips it from the response. Refresh needs an existing credential. Session listing returns IP, user agent and creation time. Invalidation removes sessions and cannot transfer them.

[Platform API tokens](https://platform.cloud.sdu.dk/overview/platform-api-tokens.html) work independently of browser client registration. On any platform choose **Connect with API tokens** at sign-in or **API tokens** in the sidebar. Opening setup launches [UCloud token creation](https://cloud.sdu.dk/app/api-tokens/create) in Edge on iOS and in the default browser elsewhere.

1. Choose **UCloud** under **Service provider** and select the intended workspace under **Available for**. Choose a short lifetime. Generate only if authorized. A platform token carries user authority and cannot be restricted to read-only by the token holder.
2. Enter the token in the masked field in the app. Never send it in chat, in a link, through MCP or to a provider. Respect managed clipboard restrictions.
3. Choose **Verify and add workspace**, check the identity, project title and expiry, then repeat for each additional workspace belonging to that account. Continue to load the dashboard. Switching sessions stops the active MCP server.
4. Tokens stay in memory by default. Choose **Save in Keychain** on Apple platforms or **Save on this device** elsewhere to revalidate saved credentials on reopening the token screen. Institutional login storage is separate. Sign out of the token session to forget saved tokens. Revoke them separately in [UCloud](https://cloud.sdu.dk/app/api-tokens).

Send only to the fixed UCloud HTTPS API without following redirects. Use the [token metadata list](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/core2/pkg/orchestrator/api_tokens.go#L201-L239) to match the hexadecimal ID in the token prefix to its decimal resource ID, checking owner, workspace, expiry and absence of a provider. Fail closed if identification is ambiguous. Confirm account and workspace before loading data. The [Core authenticator](https://github.com/SDU-eScience/UCloud/blob/490faeb63faaa2da519df168fa3206895dc00d12/core2/pkg/launcher/00_module.go#L211-L213) derives the active context from the token. Sending a different Project header does not switch that context. Keep project selection, dashboard aggregation and agent scopes limited to verified contexts. Never pass this credential through JWT decoding or session refresh. Forgetting a token locally does not revoke it in UCloud.

### Connect another device

After signing in through the browser, open **Connect another device** in the sidebar. Select individual workspaces or **Select all workspaces**. The personal workspace is included. Pick a lifetime of one hour, 24 hours (default) or seven days. **Review transfer** lists the account, workspace names and IDs. Confirming creates a separate UCloud platform token per selection. The browser session stays on the source device.

One QR holds up to 55 workspaces. For larger accounts use smaller batches. Choose **Show transfer QR → Reveal QR code**. On the other device running 1.0.3 or later, use **Connect with API tokens → Scan token QR code** and verify the displayed count. Check the resulting identity, workspaces and expiry before continuing. Windows and Linux can display codes and accept manual entry. Camera scanning is available on macOS, iOS and Android. Existing workspaces must be removed before importing replacements. A verification failure leaves the existing set intact.

Token creation stops on the first failure. The QR includes only confirmed results. Check the indicated workspace for a possible extra token before retrying. Closing the page drops the transfer from memory. It does not revoke tokens. Find the dated DFM UCloud label in UCloud’s API tokens page to revoke unused or exposed credentials. A QR contains the credentials themselves. Never share it, photograph it or show it during screen sharing.

### Transfer one workspace by QR

On any platform, open **API tokens** and select the QR icon beside a verified workspace. Stop screen sharing before choosing **Reveal QR code**. On iOS, Android or macOS choose **Connect with API tokens → Scan token QR code**. Scan only your own code. Verify the masked token and check the account and workspace before continuing. You can enter tokens manually on any platform.

The QR contains the complete reusable credential in plain text. Anyone who captures it can use it. It hides after at most 60 seconds or when the app loses focus. Hiding it does not invalidate copies. Revoke exposed tokens in UCloud. Browser sessions cannot be exported this way.

## Proposed support request

**Subject**  Native UCloud client registration for institutional sign-in on cloud.sdu.dk

Dear SDU eScience support,

We are developing DFM-UCloud, a Flutter client for macOS, iOS, Android, Linux and Windows. We want users to authenticate in their system browser through the standard UCloud WAYF, SSO and MFA flow. The application needs a UCloud API session to list projects, monitor jobs and, after explicit review, submit jobs.

On iOS, our SDU account requires Microsoft Edge. Can managed Edge return an authorization code to `dk.sdu.ucloudapp:/oauth2redirect`, or is a verified HTTPS link required?

Does cloud.sdu.dk support public native clients using the authorization code grant with PKCE S256? If so, could you provide the registration procedure, authorization and token endpoints, permitted scopes, API audience, token format, refresh and revocation policy, and a test environment? We can register separate client IDs per platform. Our desktop callback uses a temporary loopback port on 127.0.0.1. On mobile we can accommodate a registered private URI scheme or verified HTTPS links.

The external CLI login page returned “Unknown service” on production. If public client registration is unavailable, is there an approved device authorization flow or another supported application login mechanism? Please also clarify whether an isolated in-app web session is permitted and what requirements apply to distribution.

Thank you.

## Activation and verification

Send the draft through [UCloud support](https://docs.cloud.sdu.dk/help/troubleshooting.html) after review. The draft has not been sent. No production authorization endpoint or registration is assumed.

The browser option appears only in builds supplying the public Dart defines `UCLOUD_CLIENT_ID`, `UCLOUD_AUTHORIZE_URL` and `UCLOUD_TOKEN_URL`. Supply `UCLOUD_SCOPE` if specified by SDU. Both endpoints must be HTTPS on cloud.sdu.dk. Do not add a client secret. Reconcile the following assumptions with the operator before enabling this in a distributed build.

- Desktop uses `http://127.0.0.1:<ephemeral port>/callback`. The listener is closed after the callback, cancellation or timeout.
- Mobile currently proposes `dk.sdu.ucloudapp:/oauth2redirect`. Confirm authority to register that scheme with SDU. Prefer verified HTTPS links when an approved domain and app signing identities are available.
- Token responses must provide a UCloud API bearer JWT with sub and exp. A refresh token is optional. The token exchange uses standard form encoding and rejects redirects. Browser sessions are memory-only.
- Run `flutter test` for fixture and loopback checks. On real devices test login, wrong-account cancellation, back, MFA app switching, process interruption, renewal and sign-out. Verify read access to a known project without submitting any jobs.

See [integration notes](contracts.md#institutional-login-across-platforms) for the development-only CLI gate.
