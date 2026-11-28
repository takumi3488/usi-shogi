import XCTest

final class UsiShogiUITests: XCTestCase {
  @MainActor
  func testLaunchDisplaysWelcomeMessage() {
    let app = XCUIApplication()
    app.launch()

    XCTAssertTrue(app.staticTexts["Hello, World!"].waitForExistence(timeout: 5))
  }
}
