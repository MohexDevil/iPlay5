let phone = SIMD2(2796, 1290)
let uhd = SIMD2(3840, 2160)
let downsampled = RenderedVideoOutput(metalFX: uhd, drawable: phone)
precondition(downsampled.summary(sourceHeight: 1080, requestedMetalFX: true) == "1080p → 4K FX")
precondition(downsampled.drawable == phone)
precondition(downsampled.aiDetail == .off)
let enhanced = RenderedVideoOutput(metalFX: uhd, drawable: phone, aiDetail: .balanced)
precondition(enhanced.aiDetail == .balanced)
precondition(enhanced.summary(sourceHeight: 1080, requestedMetalFX: true) == downsampled.summary(sourceHeight: 1080, requestedMetalFX: true))
let direct = RenderedVideoOutput(metalFX: nil, drawable: uhd)
precondition(direct.summary(sourceHeight: 1080, requestedMetalFX: true) == "1080p · FX off")
precondition(direct.summary(sourceHeight: 720, requestedMetalFX: false) == "720p")
let spatial = RenderedVideoOutput(metalFX: SIMD2(2560, 1440), drawable: phone)
precondition(spatial.summary(sourceHeight: 720, requestedMetalFX: true) == "720p → 1440p FX")
print("Verified 4K intermediate, native output, spatial scaling and MetalFX fallback.")


let smart = LatencyProfile.smart
let ultra = LatencyProfile.ultraLow
let quality = LatencyProfile.quality
precondition(smart.allowsGeneratedFrame(inFlight: 0))
precondition(!smart.allowsGeneratedFrame(inFlight: 1))
precondition(!smart.shouldDropDecodedFrame(gpuPending: 1, presentationPending: 1, recentPresentation: true, capturing: false))
precondition(smart.shouldDropDecodedFrame(gpuPending: 0, presentationPending: 2, recentPresentation: true, capturing: false))
precondition(smart.shouldDropDecodedFrame(gpuPending: 2, presentationPending: 0, recentPresentation: false, capturing: false))
precondition(!smart.shouldDropDecodedFrame(gpuPending: 0, presentationPending: 3, recentPresentation: false, capturing: false))
precondition(!smart.shouldDropDecodedFrame(gpuPending: 3, presentationPending: 3, recentPresentation: true, capturing: true))
precondition(!ultra.allowsInterpolation)
precondition(!ultra.allowsGeneratedFrame(inFlight: 0))
precondition(ultra.shouldDropDecodedFrame(gpuPending: 1, presentationPending: 0, recentPresentation: false, capturing: false))
precondition(!ultra.shouldDropDecodedFrame(gpuPending: 0, presentationPending: 1, recentPresentation: false, capturing: false))
precondition(!quality.shouldDropDecodedFrame(gpuPending: 2, presentationPending: 2, recentPresentation: true, capturing: false))
precondition(quality.shouldDropDecodedFrame(gpuPending: 3, presentationPending: 3, recentPresentation: true, capturing: false))
precondition(quality.allowsGeneratedFrame(inFlight: 1))
precondition(!quality.allowsGeneratedFrame(inFlight: 2))
print("Verified latency policy, queue thresholds, stale presentation recovery and frame capture behavior.")

let fixed = LatencyProfile.qualityLowLatency
precondition(fixed.allowsInterpolation)
precondition(!fixed.shouldDropDecodedFrame(gpuPending: 0, presentationPending: 0, recentPresentation: true, capturing: false))
precondition(fixed.shouldDropDecodedFrame(gpuPending: 1, presentationPending: 0, recentPresentation: true, capturing: false))
precondition(!fixed.shouldDropDecodedFrame(gpuPending: 1, presentationPending: 1, recentPresentation: true, capturing: false, interpolating: true))
precondition(fixed.shouldDropDecodedFrame(gpuPending: 2, presentationPending: 0, recentPresentation: true, capturing: false, interpolating: true))
precondition(!fixed.shouldDropDecodedFrame(gpuPending: 0, presentationPending: 2, recentPresentation: false, capturing: false))
precondition(!fixed.shouldDropDecodedFrame(gpuPending: 3, presentationPending: 3, recentPresentation: true, capturing: true))
precondition(fixed.allowsGeneratedFrame(inFlight: 0, gpuPending: 0))
precondition(fixed.allowsGeneratedFrame(inFlight: 1, gpuPending: 0))
precondition(!fixed.allowsGeneratedFrame(inFlight: 2, gpuPending: 0))
precondition(!fixed.allowsGeneratedFrame(inFlight: 0, gpuPending: 1))
print("Verified fixed 4K low-latency policy and interpolation queue limits.")

let native = LatencyProfile.native
precondition(native.allowsInterpolation)
precondition(native.shouldDropDecodedFrame(gpuPending: 1, presentationPending: 0, recentPresentation: true, capturing: false))
precondition(!native.shouldDropDecodedFrame(gpuPending: 1, presentationPending: 1, recentPresentation: true, capturing: false, interpolating: true))
precondition(!native.allowsGeneratedFrame(inFlight: 0, gpuPending: 1))
let source = SIMD2(1920, 1080)
let screen = SIMD2(2868, 1320)
let fit = NativeRenderGeometry.make(source: source, display: screen, fill: false)!
precondition(fit.input == source && fit.output == SIMD2(2347, 1320))
let fill = NativeRenderGeometry.make(source: source, display: screen, fill: true)!
precondition(fill.output == screen && fill.input == SIMD2(1920, 884))
let tabletFit = NativeRenderGeometry.make(source: source, display: SIMD2(2732, 2048), fill: false)!
precondition(tabletFit.output == SIMD2(2732, 1537))
let tabletFill = NativeRenderGeometry.make(source: source, display: SIMD2(2732, 2048), fill: true)!
precondition(tabletFill.output == SIMD2(2732, 2048) && tabletFill.input == SIMD2(1441, 1080))
precondition(NativeRenderGeometry.make(source: source, display: SIMD2(0, 1320), fill: false) == nil)
print("Verified native fit/fill geometry and fixed low-latency policy.")

let priority = LatencyProfile.qualityPriority
precondition(priority.allowsInterpolation)
precondition(!priority.shouldDropDecodedFrame(gpuPending: 1, presentationPending: 1, recentPresentation: true, capturing: false, interpolating: true))
precondition(!priority.shouldDropDecodedFrame(gpuPending: 0, presentationPending: 1, recentPresentation: true, capturing: false, interpolating: true))
precondition(priority.smoothingDepthLimit == 1 && priority.smoothingCalmSeconds == 3)
precondition(native.smoothingDepthLimit == 2 && native.smoothingCalmSeconds == 10)
for pending in 0...3 {
	for presented in 0...3 {
		precondition(priority.allowsGeneratedFrame(inFlight: presented, gpuPending: pending) == native.allowsGeneratedFrame(inFlight: presented, gpuPending: pending))
		for interpolating in [false, true] {
			precondition(priority.shouldDropDecodedFrame(gpuPending: pending, presentationPending: presented, recentPresentation: true, capturing: false, interpolating: interpolating) == native.shouldDropDecodedFrame(gpuPending: pending, presentationPending: presented, recentPresentation: true, capturing: false, interpolating: interpolating))
		}
	}
}
print("Verified quality-preserving latency priority.")

precondition(FrameGenerationCadence.canInterpolate(displayHz: 120, gameFrameInterval: 1.0 / 60))
precondition(!FrameGenerationCadence.canInterpolate(displayHz: 60, gameFrameInterval: 1.0 / 60))
precondition(FrameGenerationCadence.canInterpolate(displayHz: 60, gameFrameInterval: 1.0 / 30))
precondition(!FrameGenerationCadence.canInterpolate(displayHz: 0, gameFrameInterval: 1.0 / 30))
print("Verified display-aware frame generation cadence without stream downgrade.")

let streamInterval = 1.0 / 60.0
var cadence = FrameGenerationCadence()
// Alternate new and repeat pictures for a 30 FPS game in a 60 FPS stream.
for i in 0..<16 {
	let gap = cadence.observe(repeated: i % 2 == 1, streamInterval: streamInterval)
	if gap != nil { cadence.didSubmitRealFrame() }
}
precondition(cadence.alternatingRepeats)
for _ in 0..<30 {
	let gap = cadence.observe(repeated: false, streamInterval: streamInterval)
	precondition(gap == 2 * streamInterval)
	// The previous real picture awaits its refresh, but the GPU is ready.
	precondition(priority.allowsGeneratedFrame(inFlight: 1, gpuPending: 0))
	precondition(FrameGenerationCadence.canInterpolate(displayHz: 60, gameFrameInterval: gap!))
	cadence.didSubmitRealFrame()
	// A repeat arriving while both members of the pair await presentation
	// is observed and discarded before it can count as a queue drop.
	precondition(cadence.observe(repeated: true, streamInterval: streamInterval) == nil)
}
// When the original really was dropped, its repeat is still a real picture.
precondition(cadence.observe(repeated: false, streamInterval: streamInterval) == 2 * streamInterval)
precondition(priority.shouldDropDecodedFrame(gpuPending: 2, presentationPending: 2,
	recentPresentation: true, capturing: false, interpolating: true))
precondition(cadence.observe(repeated: true, streamInterval: streamInterval) == streamInterval)
cadence.didSubmitRealFrame()
precondition(cadence.observe(repeated: false, streamInterval: streamInterval) == 2 * streamInterval)
cadence.didSubmitRealFrame()
for _ in 0..<16 {
	precondition(cadence.observe(repeated: false, streamInterval: streamInterval) == streamInterval)
	cadence.didSubmitRealFrame()
}
precondition(!cadence.alternatingRepeats)
print("Verified 30-to-60 cadence with one pending presentation, repeat suppression, and recovery of a dropped original.")

precondition(LatencyProfile.selectableProfiles.allSatisfy(\.allowsInterpolation))
precondition(ConnectionRetryTiming.settingsDelay(attempt: 1, fast: true) == 0.8)
precondition(ConnectionRetryTiming.settingsDelay(attempt: 2, fast: true) == 1.5)
precondition(ConnectionRetryTiming.settingsDelay(attempt: 3, fast: true) == 3)
precondition(ConnectionRetryTiming.settingsDelay(attempt: 4, fast: true) == 5)
precondition(ConnectionRetryTiming.settingsDelay(attempt: 1, fast: false) == 5)
print("Verified selectable quality profiles and reconnect timing.")

var automatic = AdaptiveLatencyController()
precondition(automatic.profile == .qualityPriority)
precondition(!automatic.sample(networkUnstable: true, presentationPressure: true, gpuHeadroom: true))
precondition(automatic.sample(networkUnstable: true, presentationPressure: true, gpuHeadroom: true))
precondition(automatic.profile == .native)
for _ in 0..<7 { precondition(!automatic.sample(networkUnstable: false, presentationPressure: false, gpuHeadroom: true)) }
precondition(automatic.sample(networkUnstable: false, presentationPressure: false, gpuHeadroom: true))
precondition(automatic.profile == .qualityPriority)
for _ in 0..<5 { precondition(!automatic.sample(networkUnstable: false, presentationPressure: true, gpuHeadroom: false)) }
for _ in 0..<4 { precondition(!automatic.sample(networkUnstable: false, presentationPressure: true, gpuHeadroom: true)) }
precondition(automatic.sample(networkUnstable: false, presentationPressure: true, gpuHeadroom: true))
precondition(automatic.profile == .quality)
precondition(!automatic.sample(networkUnstable: true, presentationPressure: true, gpuHeadroom: true))
precondition(automatic.sample(networkUnstable: true, presentationPressure: true, gpuHeadroom: true))
precondition(automatic.profile == .native)
automatic.resetEvidence()
for _ in 0..<7 { precondition(!automatic.sample(networkUnstable: false, presentationPressure: false, gpuHeadroom: true)) }
precondition(automatic.sample(networkUnstable: false, presentationPressure: false, gpuHeadroom: true))
precondition(automatic.profile == .qualityPriority)
print("Verified automatic latency transitions, hysteresis, GPU headroom and network precedence.")

precondition(FrameRateMetrics.rate(delta: 60, elapsed: 1.2) == 50)
precondition(FrameRateMetrics.rate(delta: -1, elapsed: 1) == 0)
precondition(FrameRateMetrics.rate(delta: 30, elapsed: 0) == nil)
precondition(FrameRateMetrics.estimatedGameFPS(streamFPS: 60, alternatingRepeats: true) == 30)
precondition(FrameRateMetrics.estimatedGameFPS(streamFPS: 60, alternatingRepeats: false) == nil)
print("Verified actual elapsed FPS and conservative game cadence estimate.")
