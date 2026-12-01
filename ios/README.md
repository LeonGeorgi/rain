# Rain for iPhone and iPad

Native SwiftUI app for this project's published precipitation data. Open [Rain.xcodeproj](Rain.xcodeproj) in Xcode 16 or newer and run the **Rain** scheme on an iOS 17+ device or simulator. To install on your own device, select a development team under **Signing & Capabilities** and change the bundle identifier if needed.

The app loads `stations.json` and each station's `history.json` and `current.json` from `https://rain.leongeorgi.de/data/`. The existing GitHub cron job updates these files, then publishes them through GitHub Pages. The app does not call weather providers directly. Previously loaded files remain available offline in the app cache. Updates follow the manifest revisions; use the toolbar button or pull to refresh.

The analysis follows the website's core rules: complete historical years only, provider-specific quality codes, interpolated quantiles, leap-day rainfall included in annual totals without a separate chart point, and the exact curve stopping at the first gap. The daily trend uses a Gaussian kernel with σ = 11 days. The iOS app focuses on station selection, yearly views, charts, and summary metrics. The website's map and export tools are not included.
