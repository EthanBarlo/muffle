<img src="assets/icon.svg" width="96" height="96" alt="Muffle icon">

# Muffle

A tiny macOS menu bar app for the Sony WH-1000XM6.

<img src="assets/screenshot.png" width="360" alt="Muffle's menu bar panel: noise cancelling, ambient sound and off buttons, an ambient level slider, battery level, and the avoid-headphone-mic toggle with a microphone picker">

It does three things, and shows the headphones' battery level:

- **Noise cancelling / Ambient sound / Off**, and follows changes made with the
  headphones' own button
- **Ambient level** slider (1–20), applied live while you drag
- **Avoid headphone mic**: keeps the Mac's default input on a microphone you choose
  (built-in, USB, iPhone…), so calls don't switch the headphones into low-quality
  headset mode. If that mic is unplugged, the built-in mic stands in until it's back.

It talks to the headphones directly over Bluetooth using Sony's control protocol. No phone
or Sony account needed.

## Install

Download the latest **Muffle-x.y.z.dmg** from
[Releases](../../releases/latest), open it and drag Muffle to Applications. Builds are signed
with a Developer ID and notarized by Apple. On first launch macOS asks for Bluetooth access.

Requires macOS 14 or later, on Apple silicon or Intel.

**Zoom, Teams, Discord** and similar apps pick their microphone in their own settings and
ignore the system default. Set them to your chosen mic once.

## Build from source

Needs Xcode 16 or later.

```sh
./build.sh            # build/Muffle.app (universal) and build/sonyctl
./build.sh install    # also copy to ~/Applications and launch
```

`build.sh` signs with the first *Developer ID Application* certificate in your keychain, or
ad-hoc if there isn't one (fine for running locally).

## Releasing

Releases are built, signed and notarized on a Mac, then published with `gh`:

```sh
./release.sh 1.1.0               # build, notarize, tag v1.1.0, create the GitHub release
./release.sh 1.1.0 --no-publish  # stop after dist/Muffle-1.1.0.dmg
```

One-time setup: a Developer ID Application certificate in the login keychain,
`gh auth login`, and notarization credentials stored with
`xcrun notarytool store-credentials muffle-notary --apple-id <email> --team-id <team> --password <app-specific password>`.

## Project layout

| Path | What |
| --- | --- |
| `Sources/HeadphonesCore` | Sony protocol framing, the Bluetooth link, CoreAudio input routing |
| `Sources/Muffle` | The menu bar app (SwiftUI) |
| `Sources/sonyctl` | Command-line tool for testing: `sonyctl status \| nc \| off \| ambient 12 \| mic` (`-v` prints raw frames) |
| `scripts/make-icon.sh` | Regenerates `Resources/AppIcon.icns` from `assets/icon.svg` |

The headphones accept one control connection at a time, so quit Muffle before using
`sonyctl`. Only the noise-control get/set commands can be sent (`SonyLink.allowedOpcodes`),
so Muffle can never send power-off, reset or firmware commands by mistake.

## Credits

Protocol details from [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient)
(MIT) and [Hush](https://github.com/ismoilovdevml/hush) (MIT), both of which build on
[Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge)'s reverse-engineering work.

Muffle is not affiliated with or endorsed by Sony. WH-1000XM6 is a trademark of Sony Group
Corporation.

MIT License.
