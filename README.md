# SonoBar

[![SonoBar menu bar](docs/images/sonobar-hero-1600x900.png)](docs/images/sonobar-hero-1600x900.png)

SonoBar is a free, open-source macOS menu-bar app for controlling Sony headphones and earbuds. From the panel under the menu-bar icon you can switch noise cancelling and ambient sound, change sound options including DSEE, pick an equalizer, and set power and auto-off.

## Features

What the panel can do today:

- **Battery.** A battery row in the panel. Earbuds show left, right, and the case. Over-ear headphones show one percentage. A charging reading is labeled. Tested on a WF-1000XM6 in December 2026. On the other models this row is supported and not yet tested on hardware.
- **Listening.** Noise cancelling, ambient sound, and off. On the WH-1000XM4, wind reduction is a separate listening mode. Ambient sound has a level slider.
- **Sound.** Focus on voice, speak-to-chat, and DSEE. Speak-to-chat also has sensitivity and a resume time. Auto ambient appears on the WH-1000XM6 and the WF-1000XM6. Speak-to-chat, including sensitivity and resume time, was tested on a WF-1000XM6 in December 2026. On the other models it is supported and not yet tested on hardware.
- **Equalizer.** Presets for the connected model, plus a custom curve you apply from the band sliders. Ten-band models can save, rename, and delete named curves on this Mac, and can optionally apply a curve or a listening mode when an app comes to the front (for example Zoom to Ambient). That automation uses the normal frontmost-app notification and does not ask for Accessibility. Saved curves and app rules were tested on a WF-1000XM6 in December 2026. On the other ten-band model, the WH-1000XM6, they are supported and not yet tested on hardware.
- **Power.** Auto-off choices (including when the headphones are taken off), launch at login, and a low-battery notification. The notice defaults to 20%, fires once each time the level drops to a new reading at or below that line, and skips the case unless you include it. The low-battery notice was tested on a WF-1000XM6 in December 2026. On the other models it is supported and not yet tested on hardware.
- **Devices.** On protocol v2 and v3, if the headset advertises the multipoint list, the panel shows paired and connected devices and can switch playback or connect and disconnect one. The section stays hidden when the headset does not offer it, including on the WH-1000XM4. Multipoint was tested on a WF-1000XM6 in December 2026. On the other v2 models it is supported and not yet tested on hardware.
- **Connect.** A Connect button, a switch to connect when the headphones show up, and **Try generic protocol v2** / **Try generic protocol v3** when the paired Sony device is not one of the models below.
- **About.** Model, name, protocol, firmware, and service UUID when the headset reports them, a link to Budsy, and a button that copies the connection log.

![SonoBar panel](docs/images/sonobar-social-1080x1080.png)

## Compatibility

| Device | Status |
|---|---|
| WF-1000XM6 | Tested in December 2026 (firmware 2.0.5, protocol v3): connect, listening, sound and DSEE, equalizer, battery (left, right, and case), speak-to-chat with sensitivity and resume time, multipoint, saved curves, app rules, and low-battery notices |
| WH-1000XM6 | Supported, not yet tested |
| WH-1000XM5 | Supported, not yet tested |
| WH-1000XM4 | Supported, not yet tested |
| WF-1000XM5 | Supported, not yet tested |
| Other Sony headphones | Experimental. Connect offers **Try generic protocol v2** and **Try generic protocol v3** |

SonoBar requires **macOS 14 or later**. The app shipped from GitHub Actions is an **Apple Silicon (arm64)** build. It is not a universal binary, so it does not run on Intel Macs.

## Install

1. Download **SonoBar-macos.zip** from the latest successful [GitHub Actions](https://github.com/Repo23s/SonoBar/actions) run, or from [Releases](https://github.com/Repo23s/SonoBar/releases) when one is published.
2. Unzip it and move **SonoBar.app** to `/Applications`.
3. The app is ad-hoc signed, so macOS blocks the first launch until you approve it. Right-click SonoBar, choose **Open**, then **Open** again. Or clear the quarantine flag:

   ```bash
   xattr -dr com.apple.quarantine /Applications/SonoBar.app
   ```

4. Allow **Bluetooth** when macOS asks. SonoBar needs it to open the headphone control channel. macOS keeps handling audio.

To build it yourself on an Apple Silicon Mac with Xcode or the Command Line Tools:

```bash
swift test
bash scripts/build-macos.sh
```

## How it works

macOS already keeps an audio link to the headphones. SonoBar opens a second Bluetooth RFCOMM channel beside that link and sends Sony’s control messages on it. It does not install an audio driver.

The message layouts are a separate implementation written for SonoBar, based on public research from [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) and [SonyHeadphonesClient](https://github.com/Plutoberth/SonyHeadphonesClient). The menu-bar shell comes from Budsy. See Credits.

## Privacy

SonoBar does not use the network, does not send telemetry, and does not update firmware. Bluetooth stays on the Mac, between the app and the headphones.

## Credits

![Open source, with credit](docs/images/sonobar-credits-open-source.png)

SonoBar is based on **[Budsy](https://github.com/vedatkilic/budsy)** by **Vedat Kılıç** (Nivorbit), MIT license. Budsy is a menu-bar app for Samsung Galaxy Buds. SonoBar keeps that shell: the status item, the panel under it, launch at login, and a second Bluetooth channel beside macOS audio. The Sony control protocol is a separate implementation.

The Sony message layouts were checked against public research:

- [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) (AGPL-3.0) by the Freeyourgadget contributors
- [SonyHeadphonesClient](https://github.com/Plutoberth/SonyHeadphonesClient) by Plutoberth and contributors

No Gadgetbridge source is included in this tree. The original Budsy copyright notice is in [LICENSE](LICENSE), next to the SonoBar notice.

## Disclaimer

SonoBar is an unofficial project. It is not affiliated with, made by, or endorsed by Sony, Vedat Kılıç, or Nivorbit. WH-1000XM and WF-1000XM are trademarks of Sony.

## License

[MIT](LICENSE). Copyright (c) 2026 Repo23s, and the Budsy copyright retained in [LICENSE](LICENSE).

![Repo23s/SonoBar](docs/images/sonobar-repo-share-1200x630.png)
