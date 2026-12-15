# Connection

For the most reliable stream, use 5 GHz (or 6 GHz) Wi-Fi with the PS5 wired to the router.

## Auto bitrate

Settings, below Video. On by default.

Remembers the bitrate that works for each console on each Wi-Fi network, so you don't have to keep tuning it.

- A network iPlay5 hasn't seen starts at your **Starting bitrate** (the Bitrate slider).
- After 3 minutes or more of smooth play, the next session starts about a fifth higher, up to 100 Mbps (or your starting bitrate if that's higher).
- After a session of 60 seconds or more that dropped video, the next one starts a quarter lower, and that becomes a ceiling. Three clean sessions just under a ceiling clear it.
- It never changes the bitrate mid-game.
- Moving the bitrate slider while you play, or applying an Optimise connection suggestion, sets the bitrate for that network. In the stream menu the slider is labelled **Bitrate on this network**.
- **Forget learned bitrates** clears everything it has learned.

Networks are told apart by the phone's Wi-Fi subnet, so iPlay5 doesn't need location access to read the network name.

## Test speed and optimise

Before starting Remote Play, open **Settings › Video** and tap **Test speed and optimise**. The same button appears in a console's Video settings when **Custom settings** is on. iPlay5 measures your current internet download speed using two downloads from Cloudflare. It uses up to 33 MB and only runs when you tap the button. You can cancel while the test is running.

A successful test applies a resolution, frame rate and bitrate with room for network overhead. For example, 900 Mbps yields 1080p60 at up to 200 Mbps, and 5 Mbps yields 540p30 at 3 Mbps. The test turns off **Auto bitrate** so a value learned on Wi-Fi does not replace the recommendation. Your chosen HDR, codec, MetalFX, Frame Generation and network options are preserved. If the test fails or the measured speed is too low for a recommendation, your video settings stay as they were.

The route to your PS5 can have different capacity and depends on the console's upload link too. Use **Optimise connection** to check the quality of an active stream to the console.

## Optimise connection

Stream menu › Connection › Optimise connection. It only runs when you ask.

It watches the next 20 seconds of the stream for packet loss and lost frames, then suggests a bitrate (and network smoothing, if it would help) that you can apply with one tap, or **Keep current**. Play something with plenty of movement while it checks, because the PS5 sends much less on menus and quiet scenes. With stats showing, the countdown sits in the stats line, and the stream menu can stop the check early.

## Smooth network hiccups

Settings › Network. Off by default. For Wi-Fi that stutters.

- Waits a little longer (up to 40 ms) for video that arrives late.
- Keeps the picture moving, briefly smeared, instead of freezing when a frame is lost.
- Evens out uneven frames by holding one or two back. That costs about 17 ms per frame held, only while the network is acting up. After 10 seconds of calm it goes back to normal.

Advanced stats show what it's doing. Changing it reconnects the stream.

## Takion v20

Settings › Network. Off by default.

Offers the PS5 the newer stream protocol that recent official apps use. The console decides, and the stream stays on the usual protocol if it says no. There's no measured latency gain yet, so treat it as something to compare. Advanced stats show which protocol is in use. Changing it reconnects the stream.

## Reconnecting

- **When a working stream drops,** iPlay5 shows **Connection lost. Reconnecting…** and tries up to three times.
- **When you change a setting that needs a new connection** (resolution, frame rate, bitrate, codec, HDR, network smoothing, Takion v20), it waits 5 seconds, because the PS5 needs time to let go of the old connection, then keeps retrying until it connects or you tap **Cancel**. Several quick changes reconnect once.
- Reconnecting always uses the console's current address, even if it moved since you started.
- If it can't reconnect, the **Disconnected** screen offers **Reconnect** and **Close**.

## Switching apps

The stream stays connected while you're in another app. The picture and controller input pause while you're away.

- With **Settings › Audio › Keep playing in the background** on (the default), the game audio keeps playing and the stream stays connected for as long as you're away. See [Audio](audio.md#keep-playing-in-the-background).
- With it off, or if another app starts playing audio, iOS gives iPlay5 about 30 seconds (sometimes less). Just before that runs out, iPlay5 disconnects cleanly and reconnects when you come back, instead of showing a frozen picture.

## Quality + Latency Priority

The latency toggle changes client rendering policy, not the requested stream bitrate or the network route. Auto bitrate remains an independent user choice. For a fixed bitrate, turn Auto bitrate off separately. Congestion or long-distance propagation can still produce high ping and loss; this mode cannot guarantee low latency without sufficient bandwidth.

Network smoothing is available with every rendering profile, including Quality + Latency Priority. Takion v20 remains independently selectable and the PS5 determines whether v20 is accepted. Neither switch changes configured video quality.

## Build 20: quality-preserving latency priority

Priority keeps all user-selected features and the same Native rendering and interpolation policy. When smoothing is enabled, the decoded-frame jitter buffer targets 0–1 frames rather than 0–2, and reduces depth after 3 calm seconds rather than 10. The native packet recovery buffer remains active and unchanged. With smoothing off, Native already avoids additional decoded-frame buffering; priority makes no extra latency claim. Severe jitter can reduce smoothness; no source bitrate, resolution or FPS is forced down. Takion negotiation and PSN transport are unchanged.

## Fast PSN connection

Enabled by default, separately from video profiles. Adaptive STUN without local UPnP is tried first. On CTRL host-unreachable or timeout, the original UPnP/adaptive and STUN-only forced-guessing strategies are retained. This can avoid local discovery time on successful first attempts but can take longer when fallback is necessary. Protocol timeouts are unchanged. After settings changes the first retry delay is 0.8 seconds, then 1.5, 3 and 5 seconds, always respecting native session teardown. Disable Fast PSN connection for the original strategy order and five-second settings delay. Actual first-connection time depends on PSN, console response and NAT.

Automatic latency is a live client-side policy, not adaptive bitrate or a change to PSN transport. It selects the appropriate renderer and smoothing target using observed packet loss, new lost frames, late packets, underruns and GPU load; the RTT statistic is measured during connection setup and is not treated as live jitter. It cannot guarantee low ping or unchanged motion smoothness on an overloaded link.

## Final connection policy

The client restores the compatible UPnP/adaptive STUN first, STUN-only forced guessing second order instead of attempting three complete PSN negotiations. Fast PSN reconnect retains the 0.8-second initial settings delay and allows one fresh retry for initial CTRL errors 7/8. Established PSN stream drops are limited to one automatic retry; settings retries are bounded. Native protocol timeouts and registration are unchanged. Connecting/reconnecting overlays show elapsed time and latest trace and allow copying logs, including up to three earlier automatic attempts. No measured first-connect speed or real-network success is guaranteed.

## PSN candidate negotiation

The STUN trace reports the measured allocation separately from the offer's probing policy. A preserved port can still enable the forced recovery strategy. The actual STUN mapping is kept alongside the guesses, and the main socket checks the peer's candidates. During recovery, each auxiliary socket sends a single normal-hop-limit probe to an advertised public IPv4 endpoint. This keeps probing traffic bounded and lets it cross more than two router hops.

The client uses the PSN notifications and acknowledgements to advance session setup. It skips diagnostic session reads and retains the first RUDP or Takion datagram across the transition from UDP checks. Local candidate hints on Apple platforms come from active LAN interfaces. IPv4 offers can proceed even when there is no IPv6 socket or LAN hint. The upstream PSN offer path still uses IPv4.

The transport needs a reachable UDP path between the app and console. Some combinations of NAT, IPv6-only access and UDP filtering cannot provide that path. The PSN controller does not require manual router configuration, a VPN or a public static IP. See the [investigation and Build 1–26 history](psn-investigation.md) for the Build 25 failure, findings from Chiaki-ng and the difference between loopback and device tests.
