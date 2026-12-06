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
	case smart, ultraLow, quality
	var id: Self { self }
	var label: String {
		switch self {
		case .smart: "Smart Performance"
		case .ultraLow: "Ultra Low Latency"
		case .quality: "Ultra Quality"
		}
	}
	var allowsInterpolation: Bool { self != .ultraLow }
	var allowsNetworkSmoothing: Bool { self != .ultraLow }

	// GPU completions release this limit even if the screen stops presenting.
	func shouldDropDecodedFrame(gpuPending: Int, presentationPending: Int, recentPresentation: Bool, capturing: Bool) -> Bool {
		guard !capturing else { return false }
		let depth = max(gpuPending, recentPresentation ? presentationPending : 0)
		switch self {
		case .smart: return depth >= 2
		case .ultraLow: return depth >= 1
		case .quality: return false
		}
	}

	func allowsGeneratedFrame(inFlight: Int) -> Bool {
		switch self {
		case .smart: return inFlight == 0
		case .ultraLow: return false
		case .quality: return inFlight < 2
		}
	}
}
