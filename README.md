# SiliconPulse

A macOS 14+ menu-bar monitor. Click CPU for individual logical cores, GPU for device and processing stage utilization, or RAM or SSD for the overview. Switch views using the segmented control. The app has no Dock icon or main window.

## Screenshots

[![SiliconPulse showing CPU, GPU, RAM, and SSD usage in the macOS menu bar](Shared/menubar.png)](Shared/menubar.png)

| Overview | CPU | GPU |
| :---: | :---: | :---: |
| [![System usage overview](Shared/overview.png)](Shared/overview.png) | [![CPU usage by logical core](Shared/cpu.png)](Shared/cpu.png) | [![GPU usage by processing stage](Shared/gpu.png)](Shared/gpu.png) |

## Install without Xcode

[Download SiliconPulse.dmg](Downloads/SiliconPulse.dmg?raw=true) from the project's [Downloads folder](Downloads/). You can install the app without building or running the project.

Open the DMG, drag SiliconPulse into Applications, then launch it from Applications. This version includes the menu bar monitor only. For the desktop widget, follow the [Xcode instructions](#xcode).

## Local build

Run `Scripts/build.sh` then `open .build/SiliconPulse.app`. Quit an existing copy first. This builds an optimized, ad-hoc signed standalone monitor with Swift command line tools. It omits the desktop extension and App Sandbox.

## Xcode

Open SiliconPulse.xcodeproj in Xcode and run SiliconPulse on My Mac. This target enables App Sandbox and embeds the separate uptime WidgetKit extension. If signing requires a team, select the same team for both targets and use your own unique identifiers in the project and Scripts/build.sh, keeping the widget suffix. GPU counters may be unavailable under sandbox restrictions or on unsupported drivers.

## Metrics

- CPU shows non-idle Mach ticks across all cores since the previous sample. The first interval displays a dash.
- GPU reads device, renderer and tiler utilization from the first IOAccelerator service. The core count is shown when available. These counters do not expose individual GPU core loads. A dash indicates unavailable data.
- RAM estimates non-purgeable internal, wired and compressed physical memory. It may differ from Activity Monitor.
- SSD shows occupied capacity on the home filesystem, including space unavailable to the user. APFS shared storage and snapshots can affect this value.

App/Metrics.swift samples on a utility queue every five seconds with one second of timer tolerance. Storage refreshes roughly once per minute. App/SiliconPulseApp.swift updates the menu image only when rounded values change and creates the SwiftUI panel on demand.

The two network rows show upload (↑) and download (↓) in decimal bytes per second averaged over the last sampling interval. Click them for the overview. The first sample establishes a baseline. Rates include local network traffic on active en interfaces (typically Wi-Fi and Ethernet), excluding separate VPN tunnel and loopback counters.

The GPU tab samples private IOReport counters every two seconds while visible. Average power is the modeled GPU energy change divided by elapsed time. Average active clock weights each frequency by the time spent at that frequency, excluding OFF. Idle means no active time was observed. A dash means the first sample is pending or the counters are unavailable. This depends on the Apple Silicon device tree and can fail under App Sandbox or after OS changes. The standalone build requires no sudo.

The Xcode host app keeps App Sandbox enabled and requests a temporary IOKit exception for IOReportUserClient in App/SiliconPulse.entitlements. This permits access to hardware reporting counters, including GPU telemetry. The widget has no such exception. After changing entitlements, stop the previous process and run the newly signed app.

## Disk image

Run `Scripts/dmg.sh` to rebuild `Downloads/SiliconPulse.dmg` for Intel and Apple silicon on macOS 14+. Open the image, drag SiliconPulse into Applications, then launch it from Applications. The standalone monitor excludes the WidgetKit extension. Each build replaces the previous image. The default ad-hoc signature is for testing and Gatekeeper may block downloaded copies.

For distribution outside the App Store, install your Developer ID Application certificate with its private key. Use the exact identity from `security find-identity -v -p codesigning`. With Xcode selected, save notarization credentials once using `xcrun notarytool store-credentials SiliconPulse`. Replace the example identity below.

```sh
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" Scripts/dmg.sh &&
xcrun notarytool submit Downloads/SiliconPulse.dmg --keychain-profile SiliconPulse --wait
```

After Apple returns Accepted, attach and validate the ticket before sharing the image.

```sh
xcrun stapler staple Downloads/SiliconPulse.dmg &&
xcrun stapler validate Downloads/SiliconPulse.dmg
```

## Start at Login

Install SiliconPulse in Applications before enabling Start at Login. Select the checkbox during setup or right-click the menu bar readings and choose Start at Login. A checkmark means macOS has enabled it for your account. Choose it again to disable it. After a restart, monitoring begins when you sign in.

## Uninstall

Right-click the menu bar readings and select **Uninstall SiliconPulse…**. After confirmation, the app unregisters its login item, clears first-launch setup and quits. Copies directly in /Applications or ~/Applications also attempt to move themselves to the Trash. If macOS blocks that step, finish in Finder. Copies elsewhere offer a reset only.

Deleting the app directly in Finder skips this cleanup. macOS manages the Allow in the Menu Bar list independently and may retain old entries. Disable unwanted entries in System Settings → Menu Bar.

## Installer artwork

The standalone build regenerates the AppIcon asset catalog images and Shared/SiliconPulse.icns from Shared/app_icon.png when the PNG changes. With Xcode selected, the installer includes Assets.car and AppIcon.icns. Command Line Tools alone use the standalone ICNS file. Run `sh Scripts/icon.sh` after changing the PNG for Xcode builds. The DMG script installs ds-store and mac-alias into a project-local Python virtual environment on first use. Scripts/InstallerBackground.swift draws the Retina background and Scripts/layout.py positions the live Finder icons.
