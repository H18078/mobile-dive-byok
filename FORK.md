# Fork notes: no built-in VPN, OpenAI-compatible BYOK

This fork changes upstream Mobile Dive 1.0 (33) in two ways:

1. **No built-in VPN.** The local packet-tunnel extension is gone. Mobile Dive
   now needs a VPN that already returns `10.7.0.1` to this iPhone (for example
   **Shadowrocket** with **Include Route 10.7.0.1/32** under Settings → Other, or
   WireGuard with EMP and Included route `10.7.0.1/32`). This removes the
   Network Extension entitlement, so a **free Apple Account (Personal Team)**
   can sign the app for your own device.
2. **OpenAI-compatible BYOK ("Your own API").** A third brain, next to Skydive
   and the OpenRouter mix, that talks to any OpenAI-compatible
   `chat/completions` server with your own base URL, model ID and API key.
   Speech recognition runs on the iPhone with Apple's `SpeechTranscriber` /
   `DictationTranscriber`.

## What changed

### VPN removal

- `iOS/Route/` (PacketTunnelProvider, RecoveryRoute) and `iOS/Flight.entitlements`
  deleted; `Tests/Route/` deleted.
- `iOS/project.yml`: `MobileDiveRoute` target, its embed dependency,
  `com.apple.developer.networking.networkextension` and the
  `NetworkExtension.framework` link removed. `NSSpeechRecognitionUsageDescription`,
  `NSAppTransportSecurity.NSAllowsLocalNetworking` (for local HTTP BYOK servers)
  and updated microphone text added.
- `RecoveryTunnel.swift` rewritten: `start()` only checks
  `LoopbackProbe.hasVPN()` and `LoopbackProbe.returns()`; if no VPN returns
  `10.7.0.1`, it throws the new **MD-24 "Turn on your VPN"**. `close()` never
  stops the owner's VPN. `follow`/`search`/`progress`/`requestStop` are no-ops.
- `FlightFault.swift` + `Docs/Troubleshooting.md`: MD-24 added, texts updated.
- UI texts changed where the app used to promise a built-in VPN
  (FlightGuide, LiveView, SettingsPage → Connection, Help, App, README).
- `Tools/prepare.sh`, `Makefile`, `Tests/Flight/archive.py`,
  `Tests/Flight/run.sh` adjusted for the missing route target.

### OpenAI-compatible BYOK

- `Brain.swift`: new case `custom` ("Your own API").
- `CustomAPI.swift`: config (`base`, `model`, `key`, `pixels`) in one
  device-only Keychain item; base URL normalised to `…/v1` (HTTPS, or HTTP only
  for localhost/`.local`/private ranges); `GET /models`; `POST /chat/completions`
  with only standard fields (`model`, `messages`, `tools`, `tool_choice`,
  `temperature`, `max_tokens`, `stream: true`); redirects refused.
- `CustomAPIPage.swift`: base URL, API key, model ID, "Load models" picker,
  "Counts in pixels" toggle, Save.
- `RouterCall.swift`: optional `CustomAPI`; BYOK uses `CustomEndpoint` (no
  redirects) and relaxed SSE parsing (`data:` optional space, `[DONE]`); error
  messages name the endpoint/key/model; OpenRouter mix path unchanged.
- `LocalEars.swift` + `EarsTurn.swift` (adapted from Dnixy's PR #32,
  Apache-2.0): streaming on-device speech with sentence end detection for both
  `SpeechTranscriber` and `DictationTranscriber`.
- UI: `YourAIPage` ("Your own API" pick + server row), `SettingsPage`,
  `LiveView` (custom sheet, labels, privacy notes), `FlightGuide`
  ("Connect Your API" / "Use your own API instead").
- `Tests/Flight/LiveDouble.swift`, `Tests/Flight/run.sh`: stubs and source
  list for the isolated simulator target.

## Build

On macOS with Xcode 27.3 (iOS SDK 27), XcodeGen, Rust 1.95.0 and Python 3:

```sh
rustup toolchain install 1.95.0
rustup target add --toolchain 1.95.0 aarch64-apple-ios
FLIGHT_FETCH_LOCKED=1 bash Tools/prepare.sh
open build/TestFlight/src/MobileDive.xcodeproj
```

- Change the two bundle identifiers in `iOS/project.yml`
  (`<your>.live` and `<your>.live.Controls`) to your own; the widget suffix
  must stay `.Controls`. `DiveControls` shares the app's Keychain group.
- Select your team (a free Personal Team works: only Keychain sharing is used,
  no Network Extension). For a free account the app expires after 7 days and
  must be re-signed.
- No `providerID`/`MobileDiveRoute` provider to change any more.

## Use

1. Turn on a VPN that returns `10.7.0.1` to the iPhone. With **Shadowrocket**:
   Settings → Other → **Include Route 10.7.0.1/32** on, then reconnect. (WireGuard
   with EMP, sing-box, Surge and Clash Mi/mihomo also work — see
   `Docs/Troubleshooting.md`, Keep your own VPN.)
2. Pair, keep Developer Mode on, run **Check connection** / **Test one tap**.
   Without the VPN you will see MD-24.
3. Settings → Your AI → **Your own API**: enter the base URL (for example
   `https://api.openai.com/v1` or a local server), the API key (optional for
   keyless local servers) and the model ID. "Load models" lists `GET /models`.
4. The model must support image input (`image_url` data URLs), streaming SSE
   and tool/function calling. Turn "Counts in pixels" off for models that use
   0–1000 coordinates.
5. The first time, iOS downloads the speech model for your language (Wi-Fi
   recommended). Recognition stays on the iPhone; only text and screen
   pictures go to your server.

## DeepSeek example

DeepSeek's API is OpenAI-compatible (`https://api.deepseek.com`, `/v1` prefix
also accepted). Use model `deepseek-flash` (DeepSeek-V4.1-Flash-1214, supports
vision and tools). `deepseek-v4-pro` does not take images.

- Base URL: `https://api.deepseek.com`
- Model: `deepseek-flash`
- Counts in pixels: off (DeepSeek counts in thousandths)
- Extra request JSON: `{"thinking":{"type":"disabled"}}` — thinking mode is on
  by default and makes every step much slower.

DeepSeek V4.1 Flash is also one of the tested presets under "Your own mix"
through OpenRouter (`DeepSeek V4.1 Flash`, 10 of 14 tasks, 0.5 s a step).

## Prebuilt unsigned IPA

Every push to `main` runs `.github/workflows/ipa.yml` on GitHub's `xcode-27`
runner (Xcode 27.3, iOS SDK 27.3, Rust 1.95.0, Homebrew XcodeGen, Metal
toolchain) and publishes **MobileDive-unsigned.ipa** on the Releases page and
as a workflow artifact. The IPA is unsigned: sign it with your own certificate
or a sideloading tool (ESign, Feather, Sideloadly, AltStore). Sign the app and
its `DiveControls` widget extension together; most tools do this automatically.
A free Apple Account signs it for 7 days. With the app installed, configure
**Settings → Your AI → Your own API**; speech recognition runs on the iPhone.

## Not verified

These edits were written without a Mac or Xcode available, so `make test`,
`make ui`, `make extended` and a device build still need to be run on a Mac.
The OpenRouter mix path still uses OpenRouter's realtime speech service;
on-device speech is used by the BYOK path only.
