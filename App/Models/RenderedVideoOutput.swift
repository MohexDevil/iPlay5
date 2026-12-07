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
	case smart, ultraLow, quality, qualityLowLatency
	var id: Self { self }
	var label: String {
		switch self {
		case .smart: "Smart Performance"
		case .ultraLow: "Ultra Low Latency"
		case .quality: "Ultra Quality"
		case .qualityLowLatency: "4K Low Latency"
		}
	}
	var allowsInterpolation: Bool { self != .ultraLow }
	var allowsNetworkSmoothing: Bool { self != .ultraLow && self != .qualityLowLatency }
	/// Keep the requested 4K path for both real and interpolated pictures.
	var locks4K: Bool { self == .qualityLowLatency }

	// GPU completions release this limit even if the screen stops presenting.
	func shouldDropDecodedFrame(gpuPending: Int, presentationPending: Int, recentPresentation: Bool, capturing: Bool, interpolating: Bool = false) -> Bool {
		guard !capturing else { return false }
		let depth = max(gpuPending, recentPresentation ? presentationPending : 0)
		switch self {
		case .smart: return depth >= 2
		case .ultraLow: return depth >= 1
		case .quality: return false
		case .qualityLowLatency:
			// One real picture, or one real/generated pair, before dropping stale decoded pictures.
			return depth >= (interpolating ? 2 : 1)
		}
	}

	func allowsGeneratedFrame(inFlight: Int, gpuPending: Int = 0) -> Bool {
		switch self {
		case .smart: return inFlight == 0
		case .ultraLow: return false
		case .quality: return inFlight < 2
		case .qualityLowLatency: return inFlight == 0 && gpuPending == 0
		}
	}
}
