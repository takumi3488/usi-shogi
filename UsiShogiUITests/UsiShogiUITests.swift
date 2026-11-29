import XCTest

final class UsiShogiUITests: XCTestCase {
  @MainActor
  func testBundledRecordCanStepForwardAndBack() {
    let app = XCUIApplication()
    app.launch()

    app.buttons["action-sample"].tap()
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 5))
    app.buttons["action-back"].tap()
    XCTAssertTrue(app.staticTexts["4手目"].waitForExistence(timeout: 5))
    app.buttons["action-forward"].tap()
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testHumanMoveOffersInlinePromotionChoice() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-promotion"]
    app.launch()

    app.buttons["board-square-5c"].tap()
    app.buttons["board-square-5b"].tap()
    let promoteButton = app.buttons["成る"]
    XCTAssertTrue(promoteButton.waitForExistence(timeout: 5))
    if !promoteButton.isHittable { app.scrollViews["usi-shogi-root"].swipeUp() }
    promoteButton.tap()
    XCTAssertTrue(app.buttons["board-square-5b"].label.contains("と"))
  }

  @MainActor
  func testIllegalMoveReasonIsShownInlineWithoutChangingBoard() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-illegal"]
    app.launch()

    app.buttons["board-square-7g"].tap()
    app.buttons["board-square-7e"].tap()
    XCTAssertTrue(app.staticTexts["その駒はそこへ動けません"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["board-square-7g"].label.contains("歩"))
  }
}
