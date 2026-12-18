/// How much of the detail predicted by the on-device model to blend into the picture.
enum AIDetailMode: String, Codable, CaseIterable, Identifiable {
	case off, balanced, strong

	var id: Self { self }
	var label: String {
		switch self {
		case .off: "Off"
		case .balanced: "Balanced"
		case .strong: "Strong"
		}
	}
	var strength: Float {
		switch self {
		case .off: 0
		case .balanced: 0.65
		case .strong: 1
		}
	}
}
