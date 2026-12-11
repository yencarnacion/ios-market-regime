# Market Regime for iPhone

Open `MarketRegime.xcodeproj` in Xcode, select the MarketRegime scheme and an iPhone running iOS 17 or later, then Run. Allow Local Network access when prompted. Xcode resolves the pinned video-player packages on the first build. The app reads market data from Ethan. Provider keys stay on the server.

- **Overview** shows the regime, rotating benchmark, sector and breadth cards, spot VIX and optional live video. Tap the bias for the breakout and VWAP-reversion readings and their evidence. Use the arrows or pause to hold a card.
- **Markets** shows the regular-session benchmark and volatility charts, sector rankings and breadth trends. Times follow New York, including daylight saving time. Before the opening bell and after the close, the cards distinguish the regular close from extended-hours prices.
- **Chart** stays on your selected ticker. Use the search button to change symbols, and select 30, 60 or 120 minutes. The chart includes one-minute candles, moving averages, Bollinger bands, anchored VWAP, volume, the bid/ask and the individual trade tape. The tape speaker controls trade sounds and imbalance-wick rings.
- **Settings** controls the server addresses, Overview rotation, video and English spoken alerts. Switch off **Enable live video** to close the encoder connection and remove the player. The setting persists after relaunch. Video audio can also be muted independently.

## Home Wi-Fi and T-Mobile

On the home network the default market endpoint is `10.17.17.98:8080`. Away from home, connect NetBird on the iPhone. The app prefers Ethan’s peer address, `100.78.175.109:8080`, on cellular, and tries the alternate address if the preferred one fails. The **Active server** row identifies the address that connected. The iPhone's NetBird policy must allow access to Ethan on TCP 8080. Optional video uses the same Ethan address and port as market data when on cellular or using the NetBird peer. The Kokoro voice service (`10.17.17.99:9084`) uses the home subnet route `10.17.17.0/24`.

Market frames and individual trades are processed as they arrive. The app reconnects after a path change or return to the foreground and drops expired dashboard heartbeats. At home video prefers direct RTSP/TCP. Away from home it prefers the HTTP MPEG-TS relay on Ethan (server commit `0b32ec2` or later). If a route fails the player tries the other. Overview identifies the active video source. Automatic quality selects the encoder’s 720p substream on cellular, Low Data Mode or the NetBird market endpoint, with a three-second target buffer. The home main stream uses a one-second target. Actual video delay varies with the encoder and connection.

## Verification

Run Product → Test for model, chart and iPhone interface tests. The optional live checks use `TEST_RUNNER_MARKET_IPHONE_LIVE_URL` (Ethan HTTP address) and `TEST_RUNNER_MARKET_IPHONE_NETBIRD_URL` (Ethan peer address) in the environment of `xcodebuild test`. The failover check starts with an unreachable primary and waits for two different dashboard heartbeats from the NetBird peer.

