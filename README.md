# SiliconPulse

A macOS 14+ menu-bar monitor. Click CPU for individual logical cores, GPU for device and processing stage utilization, or RAM or SSD for the overview. Switch views using the segmented control. The app has no Dock icon or main window.

## Local build

Run `Scripts/build.sh` then `open .build/SiliconPulse.app`. Quit an existing copy first. This builds an optimized, ad-hoc signed standalone monitor with Swift command line tools. It omits the desktop extension and App Sandbox.

## Xcode

Open SiliconPulse.xcodeproj in Xcode and run SiliconPulse on My Mac. This target enables App Sandbox and embeds the separate uptime WidgetKit extension. If signing requires a team, select the same team for both targets and replace the example identifiers, keeping the widget suffix. GPU counters may be unavailable under sandbox restrictions or on unsupported drivers.

## Metrics

- CPU shows non-idle Mach ticks across all cores since the previous sample. The first interval displays a dash.
- GPU reads device, renderer and tiler utilization from the first IOAccelerator service. The core count is shown when available. These counters do not expose individual GPU core loads. A dash indicates unavailable data.
- RAM estimates non-purgeable internal, wired and compressed physical memory. It may differ from Activity Monitor.
- SSD shows occupied capacity on the home filesystem, including space unavailable to the user. APFS shared storage and snapshots can affect this value.

App/Metrics.swift samples on a utility queue every five seconds with one second of timer tolerance. Storage refreshes roughly once per minute. App/SiliconPulseApp.swift updates the menu image only when rounded values change and creates the SwiftUI panel on demand.

The two network rows show upload (↑) and download (↓) in decimal bytes per second averaged over the last sampling interval. Click them for the overview. The first sample establishes a baseline. Rates include local network traffic on active en interfaces (typically Wi-Fi and Ethernet), excluding separate VPN tunnel and loopback counters.

The GPU tab samples private IOReport counters every two seconds while visible. Average power is the modeled GPU energy change divided by elapsed time. Average active clock weights each frequency by the time spent at that frequency, excluding OFF. Idle means no active time was observed. A dash means the first sample is pending or the counters are unavailable. This depends on the Apple Silicon device tree and can fail under App Sandbox or after OS changes. The standalone build requires no sudo.

The Xcode host app keeps App Sandbox enabled and requests a temporary IOKit exception for IOReportUserClient in App/SiliconPulse.entitlements. This permits access to hardware reporting counters, including GPU telemetry. The widget has no such exception. After changing entitlements, stop the previous process and run the newly signed app.
