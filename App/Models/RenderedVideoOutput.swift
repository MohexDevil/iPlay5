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
		case .native: "Native Low Latency"
		case .qualityPriority: "Quality + Latency Priority"
		}
	}
	var allowsInterpolation: Bool { self != .ultraLow }
	var allowsNetworkSmoothing: Bool { self != .ultraLow && self != .qualityLowLatency && self != .native && self != .qualityPriority }
	/// Keep the requested 4K path for both real and interpolated pictures.
	var locks4K: Bool { self == .qualityLowLatency }
	var preservesUpscaling: Bool { self == .native || self == .qualityPriority || locks4K }

	// GPU completions release this limit even if the screen stops presenting.
	func shouldDropDecodedFrame(gpuPending: Int, presentationPending: Int, recentPresentation: Bool, capturing: Bool, interpolating: Bool = false) -> Bool {
		guard !capturing else { return false }
		let depth = max(gpuPending, recentPresentation ? presentationPending : 0)
		switch self {
		case .smart: return depth >= 2
		case .ultraLow: return depth >= 1
		case .quality: return false
		case .qualityPriority:
			// No queued GPU work; allow a presented pair to drain without stacking another pair.
			return gpuPending >= 1 || (recentPresentation && presentationPending >= (interpolating ? 2 : 1))
		case .qualityLowLatency, .native:
			// One real picture, or one real/generated pair, before dropping stale decoded pictures.
			return depth >= (interpolating ? 2 : 1)
		}
	}

	func allowsGeneratedFrame(inFlight: Int, gpuPending: Int = 0) -> Bool {
		switch self {
		case .smart: return inFlight == 0
		case .ultraLow: return false
		case .quality: return inFlight < 2
		case .qualityLowLatency, .native, .qualityPriority: return inFlight == 0 && gpuPending == 0
		}
	}
	/// In latency priority, generate only if the recent GPU budget can accommodate
	/// two full-quality draws plus interpolation without delaying the next real frame.
	func allowsInterpolationBudget(realGPUMs: Double, generationMs: Double, frameInterval: Double) -> Bool {
		guard self == .qualityPriority else { return true }
		guard realGPUMs > 0, frameInterval > 0 else { return false }
		return 2 * realGPUMs + max(0, generationMs) <= frameInterval * 1000 * 0.8
	}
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
