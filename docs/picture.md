# Picture

## Video settings

Settings › Video (also in the stream menu, and per console in [console settings](consoles-and-setup.md#per-console-settings)).

| Setting    | Options             | Default                                                                            |
| ---------- | ------------------- | ---------------------------------------------------------------------------------- |
| Resolution | 360p, 540p, 720p, 1080p | 1080p                                                                          |
| Frame rate | 30, 60 fps          | 60 fps                                                                             |
| Bitrate    | 2 to 200 Mbps       | 30 Mbps (the starting point when [Auto bitrate](connection.md#auto-bitrate) is on) |
| Codec      | H.265 (HEVC), H.264 | H.265                                                                              |
| HDR        | On, Off             | Off                                                                                |

- 1080p60 is the PS5's Remote Play limit.
- The PS5 may send less than the bitrate you ask for. Stats show what you're actually getting.
- Above 100 Mbps needs a strong connection, ideally the PS5 on Ethernet and 5 GHz or 6 GHz Wi-Fi, or you may see stutter.
- Changing these reconnects the stream.
- **Test speed and optimise** measures internet download speed and applies suitable video settings when you ask. See [Test speed and optimise](connection.md#test-speed-and-optimise).

Video is decoded by the phone's hardware and drawn with Metal at the screen's native resolution, with each frame going to the screen as soon as it's decoded.

## HDR

HDR sends 10-bit HDR10 straight to the display, and iOS handles the tone mapping. It needs H.265 (the codec picker locks to it) and HDR turned on in the PS5's video output settings. If the stream and the setting don't match, the picture is converted rather than shown with the wrong colours.

## Display

Settings › Display.

- **Picture:** **Fit** shows the whole picture, with black bars where the screen isn't 16:9. **Zoom to fill** fills the screen and crops the overflow.
- **Upscaling:**
  - **Sharp**: Catmull-Rom, crisper than a plain resize.
  - **Bilinear:** a plain resize.
  - **MetalFX Native (Spatial)** (default): scales to the visible screen area; Fill crops before scaling.
  - **MetalFX 4K:** enlarges to 3840×2160, then scales down to the screen. Can look smoother, but uses more GPU and battery.
  - MetalFX options only appear on devices that support them, and work in SDR and HDR, Fit and Zoom.
- **120 Hz screen** (on by default, ProMotion iPhones only): keeps the display at 120 Hz while streaming, so each frame waits at most about 8 ms for the next refresh instead of about 17 ms. Costs a little battery.

The FPS counter shows decoded PS5 frames → presented drawables; advanced stats separate the two rates and the requested display cadence. On a simulator, GPU completions substitute for presentation. The fixed queue policy skips stale pictures rather than intentionally downgrading the chosen scaling mode. iOS may still restrict refresh rate due to power, accessibility or thermal conditions.

Simple stream stats show **1080p → 4K FX** when the GPU has completed a 3840×2160 MetalFX pass. Advanced stats show the stream resolution, the MetalFX texture and the final output surface separately. **FX off** means the frame used the standard Metal renderer.

## AI detail

Open **Settings › Display › AI detail** before or during play. Start with **Balanced** for a soft picture. Choose **Strong** for a more pronounced effect, or **Off** (the default) when edges are already clear. Changing the setting takes effect without a reconnect. It is shared across consoles and survives the speed test.

A small neural network in the Metal shader predicts a local correction to brightness detail. It runs on your phone or tablet for both real and generated frames. MetalFX Native and MetalFX 4K apply the correction before scaling. Sharp and Bilinear support it too. The setting preserves the selected HDR, frame generation, resolution, frame rate and bitrate. Detail already missing from the stream may stay missing.

Both active levels use the same GPU work. Strong applies the entire bounded correction and Balanced uses 65%. Strong can accentuate compression artifacts. Compare the same moving scene with Off and Balanced. Advanced stats show the active AI detail level for the latest completed real frame. Check GPU time and display FPS, especially with 4K and Frame Generation enabled. [Training and synthetic test results](https://github.com/MohexDevil/iPlay5/blob/psn-remote-play/scripts/ai-detail/README.md)

## Frame generation

Settings › Display › Frame generation, or the **FG** button in the bottom-right corner of the stream (tap the corner to reveal it, tap again to toggle). Off by default.

- Makes an in-between frame for each pair the PS5 sends, so 30 fps looks like 60 and 60 like 120. It costs half a frame of extra delay.
- A game producing 60 distinct frames per second needs a 120 Hz screen to show all its generated frames.
- 30 fps games in a 60 fps stream send each frame twice. iPlay5 follows that repeat pattern even during renderer queue pressure. It can interpolate to 60 fps on a 60 Hz screen and use the second copy when the first is skipped.
- It skips the in-between frame across stream hitches, blends on fades instead of inventing motion, and keeps map icons and labels steady.
- If the phone can't keep up (for example when it gets warm), it steps its quality down and back up when there's room.
- Advanced stats show what it's doing.

Frame generation can prepare the next pair while a GPU-complete picture waits for its screen refresh. Real and generated pictures use the selected upscaling mode.

To report a frame generation problem, see [frame capture](troubleshooting.md#frame-capture).

## Stats

Settings › Display › Stats. Off by default.

- **Simple:** resolution, fps, bitrate, ping and loss on one line.
- **Advanced:** adds codec, decode time, screen refresh rate, lost frames, Takion version, frame generation and network smoothing detail, and the connected controller.

Stats sit in the black bar above the picture when there is one, or float over the top of it. They stay clear of the corner shortcuts and appear once the corner hints fade.


## Native Low Latency (Build 14)

One fixed latency policy replaces the old profile picker. Native (Spatial) is the default after a one-time migration; explicit upscaling choices made afterwards are retained. Native Fit scales the full image to the visible 16:9 area; Native Zoom to fill crops the source before scaling to the physical drawable. Fill loses some picture at the edges. Manual 4K remains available with the same queue policy. Extra network smoothing is optional and independent of the rendering profile. Frame Generation remains optional and costs roughly half a frame of delay; interpolation or decoded frames may be skipped under load. Unsupported hardware or a failed scaler uses the existing renderer fallback. Actual latency, thermal behavior and performance require physical-device testing. The stream remains up to 1080p60.

## Quality + Latency Priority

The optional latency switch preserves the configured stream resolution, frame rate, bitrate, codec, HDR, upscaling, and display mode. The renderer retains the normal Native low-latency GPU queue and frame-generation policy without an extra GPU-budget gate. It does not intentionally downgrade MetalFX. Priority reduces the decoded-frame smoothing target to one frame and returns to zero after three calm seconds. Frame generation remains optional; hardware cadence, discontinuities and normal overload handling can still skip pictures. Debug capture retains its existing queue exemption. Switching the mode itself does not require reconnecting. Actual results must be tested on physical devices.

## Adaptive Frame Generation

Enabling FG requests the fastest supported refresh on the actual stream window. The renderer checks the display cadence against the interval between distinct game frames, not merely the configured stream FPS. A 30 FPS game can be interpolated on a 60 Hz panel while a 60 FPS game needs 120 Hz to show every interpolated frame. FG stays enabled and waits for eligible pairs; it does not reduce source FPS, resolution, bitrate, or upscaling. iOS can limit physical refresh; generated frames may be skipped due to GPU pressure or network gaps.

## Independent network controls

Smooth network hiccups and Takion v20 can be selected independently with any rendering mode. The network smoothing choice is passed unchanged to the transport and frame pacer; it can add buffering delay during network instability. The latency-priority switch affects the decoded-frame smoothing buffer without disabling packet recovery or changing video quality. Toggling network smoothing or Takion reconnects the stream.

## Selectable quality-preserving latency profiles

Quality + Latency Priority uses the Native queue and a 0–1 frame smoothing target; Balanced uses the same renderer with a 0–2 target; Ultra Quality permits a bounded three-frame GPU/presentation queue and more FG work for smoothness. All preserve the selected source quality and upscaling. The actual GPU and display can still limit interpolation. Profiles can be changed live.

## Automatic latency (Build 24)

On by default, with manual profiles available when disabled. Starts each connection in Quality + Latency Priority. Samples packet loss, lost video, late packets and smoothing underruns plus render queue and GPU timing about once a second. Two consecutive unstable samples select Balanced; eight consecutive recovery samples allow leaving Balanced. Five consecutive samples of presentation pressure with stable network and GPU headroom can select Ultra Quality from Priority; sustained calm returns to Priority. Profiles retain all user-selected picture and network options and switch live. Advanced Stats shows the current profile. Smooth Network must be enabled separately for its optional buffer; Auto bitrate remains independent. Thresholds are initial heuristics, not measured real-device performance.

Advanced statistics now separate decoded stream FPS (actual elapsed sample time), estimated game FPS only when the repeat detector sees an alternating cadence, frames submitted by FG, generated FPS actually presented, total presented FPS, and screen Hz. Setup RTT is measured at connection time, not a live end-to-end input latency. Game FPS is not console engine telemetry; if cadence cannot be inferred it is unknown. The picture settings and automatic latency policy are unchanged.
