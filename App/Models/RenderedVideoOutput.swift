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
