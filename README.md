# MindWheel for iPhone and iPad

The iOS companion to MindWheel on the Mac, with the same purpose, screens and names as MindWheel for Android. The Mac
is the server. The phone talks to it over one TLS WebSocket, on the same network or over Tailscale. The contract is
`docs/remote-api.md` in the kb repo.

## Build

Needs Xcode 26 or later. The app targets iOS 18 or later.

```sh
cd MindWheelCore && swift test          # the logic: protocol, connection, pairing, models, voice turn-taking
xcodebuild -project MindWheel.xcodeproj -scheme MindWheel \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData build CODE_SIGNING_ALLOWED=NO
```

To run it on an iPhone, open `MindWheel.xcodeproj`, pick your team under Signing & Capabilities and run it. Push
needs the Push Notifications capability, which the entitlements file already asks for.

## Trying it without a Mac

`Scripts/fake-mac/fake_mac.py` is a pretend Mac with invented data (standard library only). `Scripts/sim.sh` builds
the app, pairs it with the fake Mac and opens a screen in the simulator:

```sh
python3 Scripts/fake-mac/fake_mac.py > build/fake-mac.log &
head -1 build/fake-mac.log > build/fake-invite
SIM="iPhone 17" Scripts/sim.sh test build build/test.png
```

## Pairing

1. On the Mac: Settings → Remote → turn it on → Show Pairing Code.
2. On the phone: scan the QR code with the app, or with the Camera (it opens the app). You can also paste the
   `kb://pair?…` invite.
3. Check the 6-digit code and tap Pair.

The paired Macs (hosts, port, certificate fingerprint, device token and the phone's own project) are kept in the
Keychain, on this device only. The app trusts only the certificate whose SHA-256 matches the pinned fingerprint. It
never asks for, receives or stores an API key or a signing credential.

## Connection

`ConnectionMachine` (in MindWheelCore, tested) decides what the app shows:

- On the first try, a quiet "Connecting to <Mac>…".
- After a failure, "Retrying in Ns" with Retry now. The backoff is 1, 2, 4, 8, 15 and 30 s.
- After four failed tries, "Can't reach <Mac>" with the reason and what to check.

It starts over when the network changes (`NWPathMonitor`) or the app comes to the front. A request made while the
Mac can't be reached waits a few seconds, then fails with a sentence and Retry.

## Push

iOS closes the connection soon after the app goes to the background, so the Mac also pushes through APNs:

- **When:** a review card is ready, a factory asks a question, or a session starts to need you.
- **Setting it up:** on the Mac, Settings → Remote → Push to iPhones takes an APNs key (.p8), its key ID and your
  team ID. The key stays in the Mac's Keychain.
- **On the phone:** the app sends only its device token (`push.register`).
- **While the app is connected,** messages show in the app instead.

## Voice

- **Engine:** the app asks the Mac which engine to use (`voice.config`).
- **Keyless** (the default):
  - Apple Speech, on the device when the language supports it.
  - Replies are spoken with AVSpeechSynthesizer as each sentence arrives. You pick the voice under Connection →
    Speaking voice, which suggests Enhanced and Premium voices.
  - Speech plays through the same audio engine as the microphone, with voice processing on. Talking over a reply
    therefore stops it (barge-in).
- **API:**
  - Microphone audio is streamed to the Mac as 16 kHz PCM, and 24 kHz PCM is played back.
  - The Mac holds the key.
  - If the API fails, the Mac sends `voice.fallback` and the conversation carries on keyless.
- **Audio:** play-and-record in voice-chat mode with Bluetooth (HFP and A2DP), AirPlay and the car's audio. The audio
  background mode keeps a conversation going with the screen locked.
- **Risky actions:** they ask first. Answer out loud, or tap Yes or No on the card.

## Testing other apps

The Test screen shows review cards: tests, screenshots before and after, Approve, Ask for a change, Install and
Pause. It also lists builds and previews:

- **Ad hoc iOS builds:** install from their `itms-services://` link. The Mac serves it over Tailscale HTTPS.
- **TestFlight builds:** open the TestFlight app.
- **Previews:** load in a web view that fetches every file from the Mac (`preview.get`).
- **Android builds:** never sent to an iPhone (`platform` on `pair`/`hello`).
