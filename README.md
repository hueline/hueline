<p align="center">
  <img src="design/hueline-icon/AppIcon.appiconset/icon_256x256.png" width="128" height="128" alt="Hueline app icon">
</p>

<h1 align="center">Hueline</h1>

<p align="center"><b>Hueline keeps your menu bar readable on any wallpaper, and makes it look good.</b></p>

<p align="center">Menu bar themes for macOS. Free and open source.</p>

<p align="center">
  <img src="docs/images/hero.png" width="880" alt="The menu bar on a colorful striped wallpaper. Without Hueline, white menu names sit on yellow and pink stripes. With Hueline, they sit on a much more even dark blue."><br>
  <sub>The same wallpaper without and with Hueline (Midnight Blue, medium Intensity).</sub>
</p>

<p align="center"><b><a href="https://github.com/hueline/hueline/releases">Download the beta</a></b></p>

<p align="center">
  macOS 15 or later · Apple silicon and Intel (<a href="#requirements">what has been tested</a>)<br>
  Notarized by Apple · No account · No data collection
</p>

## What it does

Hueline places a soft layer of color behind the macOS menu bar. Your wallpaper stays as it is.

- **Readable on any wallpaper.** Every theme is checked by calculation for a contrast of at least 4.5:1, even on the least favorable wallpaper and at every Intensity step.
- **12 themes.** Midnight Blue, Graphite, Sand, Sunset, Ocean, Aurora, Classic Aqua, 90s Gray, Terminal Green, Neon, Pastel and Cyberpunk.
- **Intensity.** One slider, from translucent to solid.
- **Light and dark.** Each theme has a dark and a light version. macOS picks white or black menu bar text, and Hueline uses the version that fits.
- **Several displays.** Each display gets the version that fits its own menu bar text.
- **Light on resources.** 0.0% CPU while idle and roughly 13–31 MB of memory, measured on one Mac.

Hueline lives in the menu bar and has no Dock icon. Click its icon to choose a theme.

<p align="center">
  <img src="docs/images/panel.gif" width="900" alt="Hueline's panel under the menu bar. Choosing different themes changes the menu bar at once; then the Intensity slider moves from Subtle to Solid."><br>
  <sub>Choosing themes, then moving Intensity from Subtle to Solid.</sub>
</p>

<p align="center">
  <img src="docs/images/themes.png" width="880" alt="Four full-width menu bars on the same dark wallpaper: Aurora from green to purple, Sunset from purple to red, Cyberpunk from pink through dark blue and teal to red, Neon from magenta to blue."><br>
  <sub>Four of the 12 themes, at medium Intensity.</sub>
</p>

<p align="center">
  <img src="docs/images/light-dark.png" width="880" alt="The Ocean theme on two wallpapers: light blue with black text on the light one, dark blue with white text on the dark one."><br>
  <sub>The same theme, Ocean, on a light and a dark wallpaper, at medium Intensity.</sub>
</p>

## Install

1. Download the zip from the [Releases page](https://github.com/hueline/hueline/releases) and open it.
2. Move Hueline to your Applications folder.
3. Open it. macOS asks once whether you want to open an app downloaded from the internet. Click **Open**.

Nothing else is needed, because Hueline is notarized by Apple: Apple has checked it automatically for malicious software. If macOS says that it cannot check Hueline or that it is damaged, do not open it and download it again from the Releases page.

## Requirements

- macOS 15 Sequoia or later
- A Mac with Apple silicon or an Intel processor

What has been tested so far:

| macOS | Processor | Launch test | Fully tested |
|---|---|---|---|
| 27 | Apple silicon | – | Yes, on one Mac |
| 26 | Apple silicon | Passed | No |
| 26 | Intel | Passed | No |
| 15 | Apple silicon | Passed | No |
| 15 | Intel | Not tried | No |

**Launch test** means that Hueline opened and did not crash in an automatic test on a virtual machine. How it looks there has not been checked. Hueline has never been tried on a real Mac with an Intel processor. macOS 27 needs Apple silicon.

## Privacy

Hueline only goes online to check for updates, and only if you allow it.

There is no account and no data collection. Hueline does not ask for the Screen Recording or Accessibility permission. Your settings are stored only on your Mac.

## Updates

- **In the app:** choose **Check for Updates…** in Hueline's settings, or turn on automatic checks there. They are off until you turn them on.
- **On GitHub:** choose **Watch → Custom → Releases** at the top of this page to be notified of new versions.

## Known limits and tips

- **Full screen:** in full-screen apps macOS draws its own black menu bar, so your theme is not shown there.
- **Theme not visible?** Two macOS settings draw an opaque menu bar over the theme. Turn them off to see it:
  - **Reduce transparency**, in System Settings → Accessibility → Display. Hueline's panel tells you when this one is the reason.
  - **Show menu bar background**, in System Settings → Menu Bar. Hueline cannot detect this one.
- **Several displays:** macOS updates the menu bar text color only on the display you are using. If the wallpaper changes on another display, Hueline adapts there when you next use that display.
- **Animated wallpapers:** if you use a third-party animated wallpaper app, set your system wallpaper to a similar tone. macOS decides the menu bar text color based on the system wallpaper. Without this, you may see the light version of your theme over a dark wallpaper, for example right after login. The text stays readable.
- **Low Power Mode and Reduce Motion:** Hueline keeps your theme. Themes change at once instead of fading.

## About this beta

Hueline is my first macOS app, and I build it with the help of AI. I have only been able to test it fully on macOS 27 with Apple silicon, so feedback from other Macs is especially valuable.

## Feedback

- [Report a bug](https://github.com/hueline/hueline/issues/new?template=bug_report.yml)
- [Suggest a theme](https://github.com/hueline/hueline/issues/new?template=theme_idea.yml)
- [Show how it looks on your Mac](https://github.com/hueline/hueline/issues/new?template=appearance_feedback.yml)

See [CONTRIBUTING.md](CONTRIBUTING.md) for what helps most, and [SECURITY.md](SECURITY.md) for reporting a security problem.

## Build from source

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), but no Apple Developer account.

```bash
scripts/run.sh
```

This generates `Hueline.xcodeproj`, builds a Debug version into `./build`, quits a running Hueline and opens the new build. `scripts/build-release.sh --local` builds a Release version for Apple silicon and Intel.

## Will it stay free?

Everything in Hueline today will stay free. If I add bigger extras later, some may be an optional one-time purchase. No subscriptions.

## Support

Hueline is free. If you like it, you can [buy me a coffee](https://buymeacoffee.com/wyhex). It is optional and does not unlock anything.

## License

Hueline is licensed under the [GNU General Public License v3.0](LICENSE). It includes third-party software under its own licenses, listed in [ThirdPartyLicenses.txt](Hueline/Resources/ThirdPartyLicenses.txt) and in Hueline's settings.
