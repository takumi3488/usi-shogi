import XCTest

/// The 対局操作 menu while the game clock is running.
final class GameMenuUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testResigningFromGameMenuEndsTheGameWithResult() {
    let app = launch()
    openAnalysis(app)
    startGame(app, opponent: "人間同士")
    closePanel(app)

    let menu = app.buttons["対局操作"]
    XCTAssertTrue(menu.waitForExistence(timeout: 5))
    menu.tap()
    let resign = app.buttons["投了"]
    XCTAssertTrue(resign.waitForExistence(timeout: 5))
    resign.tap()
    app.buttons["投了する"].tap()
    XCTAssertTrue(app.staticTexts["先手が投了"].waitForExistence(timeout: 5))
    let result = XCTAttachment(screenshot: app.screenshot())
    result.lifetime = .keepAlways
    add(result)
  }
}
