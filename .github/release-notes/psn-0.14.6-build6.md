This preview adds automatic PSN Remote Play over the internet and turns the full-screen player to landscape when a session opens. It is distributed by the MohexDevil fork for testing on iPhone and iPad. The changes are available to the original iPlay5 project in [pull request #4](https://github.com/reefbarman/iPlay5/pull/4).

### What changed

- Select your PS5 from your PSN account to connect from outside your home network. The app negotiates the connection with chiaki-ng and can recognize when the PS5 has accepted a start request even if the initial response is lost.
- The full-screen player requests landscape automatically when connecting or reconnecting and restores the previous orientation on exit. Windowed iPad sessions keep their window orientation.
- If a connection ends, **Copy Connection Logs** on the disconnect screen gives a timeline of registration, control and stream setup. It omits credentials, keys and private identifiers.

### Installation and testing

Download **iPlay5-0.14.6-build6.ipa** from the assets below and install it with your usual iOS sideloading tool, such as SideStore or AltStore. The SHA-256 checksum is included alongside the IPA.

The native protocol tests and the Release build passed. Packaging checks confirmed the PSN transport and the source commit inside this IPA. The original reporter confirmed remote play on build 3 and automatic landscape on build 6. Remote audio, video and controls on build 6 still need confirmation on an external Wi-Fi or mobile connection.

To help test, report the device, the type of connection and whether you received video and audio and could use the controls. If the connection drops, paste the output of **Copy Connection Logs** in [the existing issue](https://github.com/reefbarman/iPlay5/issues/3). Keep PSN sign-in details and pairing codes private.

[Build and tests](https://github.com/MohexDevil/iPlay5/actions/runs/47552638531) · [Exact app source](https://github.com/MohexDevil/iPlay5/commit/86e2fc7ef17dc8c40f072d2473c29510f6e4d509) · [Original iPlay5](https://github.com/reefbarman/iPlay5) · [chiaki-ng](https://github.com/streetpea/chiaki-ng)
