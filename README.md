<img src="assets/icon.svg" width="64" height="64" alt="">

# HeadphonesBar

A small macOS menu bar app for Sony WH-1000XM6 headphones:

- **Noise cancelling / Ambient sound / Off**
- **Ambient level** slider (1–20), applied live while you drag
- **Avoid headphone mic**: keeps the system's default input on a mic you pick (built-in, USB,
  iPhone or virtual), so calls don't switch the headphones into low-quality headset mode.
  If the chosen mic is unplugged, the built-in mic stands in until it's back.

It talks to the headphones directly over Bluetooth using Sony's own control protocol. No phone
needed.

## Build and run

Requires Xcode (or the Swift toolchain) on macOS 14+.

```sh
./build.sh            # builds build/HeadphonesBar.app and build/sonyctl
./build.sh install    # also copies the app to ~/Applications and launches it
```

To start it at login, add HeadphonesBar in System Settings → General → Login Items.

## Notes

- **Zoom, Teams, Discord, etc.** pick their microphone in their own settings and ignore the
  system default. Set them to your chosen mic once.
- **`sonyctl`** is a command-line tool for testing the protocol
  (`sonyctl status | nc | off | ambient 12 | mic`, add `-v` to print raw frames).
  The headphones accept only one control connection, so quit the app before using it.
- Only the noise-control get/set commands are allowed to be sent (`SonyLink.allowedOpcodes`),
  so the app can never send power-off, reset or firmware commands by mistake.

## Credits

Protocol details from [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient)
(MIT) and [Hush](https://github.com/ismoilovdevml/hush) (MIT), both of which build on
[Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge)'s reverse-engineering work.
