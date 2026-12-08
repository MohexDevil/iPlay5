/// Pixel sizes from the most recent real frame that completed on the GPU.
struct RenderedVideoOutput: Equatable {
	let metalFX: SIMD2<Int>?
	let drawable: SIMD2<Int>

	func summary(sourceHeight: Int32, requestedMetalFX: Bool) -> String {
		let source = sourceHeight > 0 ? "\(sourceHeight)p" : "–"
		guard let metalFX else { return requestedMetalFX ? "\(source) · FX off" : source }
		let size = metalFX == SIMD2<Int>(3840, 2160) ? "4K" : "\(metalFX.y)p"
		return "\(source) → \(size) FX"
	}
}


/// Client rendering policy. Pure Swift, shared by the app and CI tests.
enum LatencyProfile: String, Codable, CaseIterable, Identifiable {
	case smart, ultraLow, quality, qualityLowLatency, native, qualityPriority
	var id: Self { self }
	var label: String {
		switch self {
		case .smart: "Smart Performance"
		case .ultraLow: "Ultra Low Latency"
		case .quality: "Ultra Quality"
		case .qualityLowLatency: "4K Low Latency"
		case .native: "Balanced · Native"
		case .qualityPriority: "Quality + Latency Priority"
		}
	}
	var allowsInterpolation: Bool { self != .ultraLow }
	/// Keep the requested 4K path for both real and interpolated pictures.
	var locks4K: Bool { self == .qualityLowLatency }
	var preservesUpscaling: Bool { self == .quality || self == .native || self == .qualityPriority || locks4K }
	static let selectableProfiles: [Self] = [.qualityPriority, .native, .quality]
	var explanation: String {
		switch self {
		case .qualityPriority: return "Recommended for responsive play. Same full-quality rendering and FG as Balanced; smoothing targets 0–1 frames, recovers after 3 calm seconds."
		case .native: return "Full-quality rendering with a short GPU queue. Smoothing targets 0–2 frames and reduces depth after 10 calm seconds."
		case .quality: return "Allows more queued full-quality frames and interpolation work for smoother motion, at the cost of possible extra display delay. Smoothing targets 0–2 frames."
		default: return "Legacy profile."
		}
	}

	// GPU completions release this limit even if the screen stops presenting.
	func shouldDropDecodedFrame(gpuPending: Int, presentationPending: Int, recentPresentation: Bool, capturing: Bool, interpolating: Bool = false) -> Bool {
		guard !capturing else { return false }
		let depth = max(gpuPending, recentPresentation ? presentationPending : 0)
		switch self {
		case .smart: return depth >= 2
		case .ultraLow: return depth >= 1
		case .quality: return depth >= 3
		case .qualityLowLatency, .native, .qualityPriority:
			// One real picture, or one real/generated pair, before dropping stale decoded pictures.
			return depth >= (interpolating ? 2 : 1)
		}
	}

	func allowsGeneratedFrame(inFlight: Int, gpuPending: Int = 0) -> Bool {
		switch self {
		case .smart: return inFlight == 0
		case .ultraLow: return false
		case .quality: return inFlight < 2 && gpuPending < 2
		case .qualityLowLatency, .native, .qualityPriority: return inFlight == 0 && gpuPending == 0
		}
	}
	/// Preserve the normal full-quality renderer and FG cadence. Priority only
	/// bounds the optional decoded-frame jitter buffer and its recovery time.
	var smoothingDepthLimit: Int { self == .qualityPriority ? 1 : 2 }
	var smoothingCalmSeconds: Double { self == .qualityPriority ? 3 : 10 }
}

/// Scale only the visible pixels; Fill crops the input before upscaling.
struct NativeRenderGeometry: Equatable {
	let input: SIMD2<Int>
	let output: SIMD2<Int>
	static func make(source: SIMD2<Int>, display: SIMD2<Int>, fill: Bool) -> Self? {
		guard source.x > 0, source.y > 0, display.x > 0, display.y > 0 else { return nil }
		let sx = Double(display.x) / Double(source.x)
		let sy = Double(display.y) / Double(source.y)
		if fill {
			let scale = max(sx, sy)
			let w = max(1, min(source.x, Int((Double(display.x) / scale).rounded())))
			let h = max(1, min(source.y, Int((Double(display.y) / scale).rounded())))
			return Self(input: SIMD2(w, h), output: display)
		}
		let scale = min(sx, sy)
		let w = max(1, min(display.x, Int((Double(source.x) * scale).rounded())))
		let h = max(1, min(display.y, Int((Double(source.y) * scale).rounded())))
		return Self(input: source, output: SIMD2(w, h))
	}
}

/// Frame generation must fit the physical display cadence, not just the requested stream FPS.
/// A 60 Hz panel can interpolate a 30 FPS game carried in a 60 FPS stream.
enum FrameGenerationCadence {
	static func canInterpolate(displayHz: Double, gameFrameInterval: Double) -> Bool {
		guard displayHz > 0, gameFrameInterval > 0 else { return false }
		return displayHz * gameFrameInterval >= 1.95
	}
}

/// First retry is quick; subsequent retries allow the console to release its old session.
enum ConnectionRetryTiming {
	static func settingsDelay(attempt: Int, fast: Bool) -> Double {
		guard fast else { return 5 }
		switch attempt { case ...1: return 0.8; case 2: return 1.5; case 3: return 3; default: return 5 }
	}
}

/// Automatic full-quality latency policy. Samples are taken once per second while
/// playing. Network instability wins over optional presentation queue headroom.
struct AdaptiveLatencyController {
	private(set) var profile: LatencyProfile = .qualityPriority
	private var candidate: LatencyProfile?
	private var consecutive = 0

	mutating func resetEvidence() {
		candidate = nil
		consecutive = 0
	}

	@discardableResult
	mutating func sample(networkUnstable: Bool, presentationPressure: Bool, gpuHeadroom: Bool) -> Bool {
		let target: LatencyProfile
		if networkUnstable {
			target = .native
		} else if presentationPressure && gpuHeadroom {
			target = .quality
		} else {
			target = .qualityPriority
		}
		guard target != profile else {
			resetEvidence()
			return false
		}
		if candidate == target { consecutive += 1 }
		else { candidate = target; consecutive = 1 }
		// React to jitter promptly, but require sustained evidence before increasing
		// presentation queue depth or reducing the network safety margin.
		let required = networkUnstable ? 2 : (profile == .native ? 8 : target == .quality ? 5 : 8)
		guard consecutive >= required else { return false }
		profile = target
		resetEvidence()
		return true
	}
}

/// FPS from real elapsed time rather than assuming the timer ran exactly once per second.
enum FrameRateMetrics {
	static func rate(delta: Int, elapsed: Double) -> Double? {
		guard elapsed.isFinite, elapsed > 0 else { return nil }
		return Double(max(0, delta)) / elapsed
	}
	static func estimatedGameFPS(streamFPS: Double, alternatingRepeats: Bool) -> Double? {
		guard alternatingRepeats, streamFPS.isFinite, streamFPS > 0 else { return nil }
		return streamFPS / 2
	}
}
