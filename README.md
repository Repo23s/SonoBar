# SonoBar

Menu-bar controls for Sony WH-1000XM4, WH-1000XM5, WH-1000XM6, WF-1000XM5, and WF-1000XM6 on Apple Silicon Macs (macOS 14 and later).

SonoBar opens Sony’s Bluetooth RFCOMM control channel next to the audio link macOS already has. It does not install an audio driver, and it does not update firmware.

**SonoBar is an unofficial project. It is not made or endorsed by Vedat Kılıç, Nivorbit, or Sony.** WH-1000XM and WF-1000XM are trademarks of Sony.

## Credits

SonoBar is based on **[Budsy](https://github.com/vedatkilic/budsy)** by **Vedat Kılıç** (Nivorbit), MIT license. Budsy is a menu-bar app for Samsung Galaxy Buds. SonoBar keeps that shell: the status item, the panel under it, launch at login, auto-connect when the headphones show up, and the pattern of a second RFCOMM channel beside macOS audio. The Samsung protocol is gone. The Sony protocol is a separate implementation.

The original Budsy copyright notice is in [LICENSE](LICENSE), next to the SonoBar notice.

The Sony message layouts were reimplemented from published descriptions and captured frames, not by copying another project’s source into this tree:

- [PROTOCOL.md](https://github.com/ncr/omarchy-headphones/blob/main/PROTOCOL.md) in ncr/omarchy-headphones (MIT) — framing, escaping, and WH-1000XM4 / WH-1000XM5 captures
- [mos9527/SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient) (MIT) — command numbers and field order
- [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) (GPL-3.0) was read as a cross-check only. No GPL code is included, so SonoBar stays MIT.

## What each model can do

| | WH-1000XM4 | WH-1000XM5 | WH-1000XM6 | WF-1000XM5 | WF-1000XM6 |
|---|---|---|---|---|---|
| Protocol | v1 | v2 | v2 | v2 | v3 |
| Service UUID | `96CC203E-5068-46AD-B32D-E316F5E069BA` | `956C7B26-D49A-4BA8-B03F-B17D393CB6E2` | same v2 UUID | same v2 UUID | same v2 UUID |
| Battery | one percentage | one percentage | one percentage | left, right, and case | left, right, and case |
| Noise cancelling / ambient / off | yes, plus wind reduction | yes | yes | yes | yes |
| Ambient level and focus on voice | yes | yes | yes | yes | yes |
| Speak-to-chat | yes | yes | yes | yes | yes |
| Auto ambient | no (the phone app’s Adaptive Sound Control is not a headset command) | no | yes | no | yes |
| Equalizer | classic presets and 6 custom bands | classic presets and 6 custom bands | Off, Heavy, Clear, Hard, Soft, Custom, 10 bands | classic presets and 6 custom bands | Off, Game, Heavy, Clear, Hard, Soft, Custom, 10 bands |
| DSEE | yes | yes | yes | yes | yes |
| Auto power off | yes | yes | yes | yes | yes |

Every model also gets connection status, auto-connect when a paired set appears, and launch at login. Controls a model does not implement are left out of the panel.

## What was checked without headphones

`swift test` covers framing, escaping, checksums, split and glued frames, a rejected checksum, command builders, and response parsers for each model. The vectors include published bytes:

- handshake `3e 0c 00 00 00 00 02 00 00 0e 3c`
- ACK sequence flip
- the escaped payload example from the protocol notes
- WH-1000XM4 noise-control writes (off, noise cancelling, ambient level 20)
- the WH-1000XM5 ambient frame `3e 0c 01 00 00 00 07 68 17 01 01 01 00 0a a0 3c`

## What has not been tried on hardware

Nothing in this repository was run against a real headset. Treat every control as unverified on the metal until you try it:

- WH-1000XM4 noise-control bytes match a published capture. Battery, equalizer, DSEE, speak-to-chat, and auto power off follow the v1 message layout and were not round-tripped here.
- WH-1000XM5 noise cancelling on inquired type `0x17` matches a published capture. The other v2 commands were not round-tripped here.
- WH-1000XM6 answers noise-control reads on `0x17` and is documented as notifying later changes on `0x19`, including auto ambient. That wider block is parsed and can be written. It was not captured again for this project. The ten-band equalizer uses the preset ids published for firmware that accepts Heavy / Clear / Hard / Soft / Custom. Band labels in the panel are positions, not Sony’s frequency names.
- WF-1000XM5 uses the same v2 channel and the left/right and case battery messages. Which noise-control inquired type a given firmware answers, and whether auto power off uses the wearing-detection variant, was not confirmed on a pair.

A headset can ACK a write and then ignore it. The panel updates from the reply or notification, and also moves immediately when you click. If a setting snaps back, that model did not accept the write.

## Build on a Mac

Apple Silicon, macOS 14 or later, with Xcode or the Command Line Tools:

```bash
swift test
bash scripts/build-macos.sh
```

`swift test` does not need headphones. The script compiles an arm64 binary, wraps it as `SonoBar.app`, and ad-hoc signs it (`codesign --sign -`). It does not use a Developer ID and it does not notarize.

GitHub Actions (`.github/workflows/macos.yml`) runs the same tests and uploads `SonoBar-macos.zip` from a `macos-15` runner, which is Apple Silicon. That zip is the build to copy to another Mac. The binary still declares a minimum of macOS 14.

## Install the ad-hoc app

1. Unzip and move **SonoBar** to `/Applications`.
2. Clear the quarantine flag if macOS downloaded the zip:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/SonoBar.app"
   ```

3. **Right-click** SonoBar → **Open** → **Open**. The first launch of an ad-hoc app is blocked until you do that (or use System Settings → Privacy & Security → Open Anyway).
4. Allow **Bluetooth** when macOS asks. The usage string is in the app’s Info.plist. Without it the control channel cannot open. Audio keeps working either way.
5. Launch at login is off until you turn it on. An ad-hoc app usually has to live in `/Applications`, and macOS may ask you to approve the login item.

`--demo` opens a stand-in WH-1000XM5 so the panel can be looked at with nothing paired. `--demo --model WH-1000XM6` (or `WF-1000XM5`, `WH-1000XM4`) switches the stand-in.

## macOS 27

The binary is arm64 and declares a minimum of macOS 14, so it is the slice an Apple Silicon Mac on macOS 27 can run. It has not been launched on macOS 27. Gatekeeper on that release may still require the right-click Open step and `xattr` above. There is no notarized or Developer ID build.
