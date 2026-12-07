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
	case smart, ultraLow, quality, qualityLowLatency, native
	var id: Self { self }
	var label: String {
		switch self {
		case .smart: "Smart Performance"
		case .ultraLow: "Ultra Low Latency"
		case .quality: "Ultra Quality"
		case .qualityLowLatency: "4K Low Latency"
		case .native: "Native Low Latency"
		}
	}
	var allowsInterpolation: Bool { self != .ultraLow }
	var allowsNetworkSmoothing: Bool { self != .ultraLow && self != .qualityLowLatency && self != .native }
	/// Keep the requested 4K path for both real and interpolated pictures.
	var locks4K: Bool { self == .qualityLowLatency }
	var preservesUpscaling: Bool { self == .native || locks4K }

	// GPU completions release this limit even if the screen stops presenting.
	func shouldDropDecodedFrame(gpuPending: Int, presentationPending: Int, recentPresentation: Bool, capturing: Bool, interpolating: Bool = false) -> Bool {
		guard !capturing else { return false }
		let depth = max(gpuPending, recentPresentation ? presentationPending : 0)
		switch self {
		case .smart: return depth >= 2
		case .ultraLow: return depth >= 1
		case .quality: return false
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
		case .qualityLowLatency, .native: return inFlight == 0 && gpuPending == 0
		}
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

/// A temporary policy for congested links; the saved quality settings are never overwritten.
enum NetworkLatencyPolicy {
	static let defaultCapMbps = 10
	static func requestedBitrate(configured: Int, cap: Int) -> Int {
		min(max(5, configured), min(20, max(5, cap)))
	}
}
