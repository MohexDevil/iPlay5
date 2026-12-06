import XCTest

final class OrientationUITests: XCTestCase {
	func testEnteringReconnectingAndLeavingWhileDeviceIsUpright() {
		XCUIDevice.shared.orientation = .portrait
		let app = XCUIApplication()
		app.launch()
		for _ in 0..<2 {
			XCTAssertTrue(app.staticTexts["Menu portrait"].waitForExistence(timeout: 12))
			app.buttons["Open stream"].tap()
			XCTAssertTrue(app.staticTexts["Stream landscape"].waitForExistence(timeout: 12))
			for _ in 0..<2 {
				app.buttons["Simulate connection"].tap()
				XCTAssertTrue(app.buttons["Simulate disconnect"].waitForExistence(timeout: 3))
				XCTAssertTrue(app.staticTexts["Stream landscape"].exists)
				app.buttons["Simulate disconnect"].tap()
				XCTAssertTrue(app.buttons["Simulate connection"].waitForExistence(timeout: 3))
			}
			app.buttons["Close stream"].tap()
		}
		XCTAssertTrue(app.staticTexts["Menu portrait"].waitForExistence(timeout: 12))
	}
}
