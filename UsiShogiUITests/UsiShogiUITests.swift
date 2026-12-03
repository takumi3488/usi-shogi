import XCTest

final class UsiShogiUITests: XCTestCase {
  @MainActor
  func testBundledRecordCanStepForwardAndBack() {
    let app = XCUIApplication()
    app.launch()

    app.buttons["その他"].tap()
    app.buttons["サンプル"].tap()
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 5))
    app.buttons["action-back"].tap()
    XCTAssertTrue(app.staticTexts["4手目"].waitForExistence(timeout: 5))
    app.buttons["action-forward"].tap()
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSoundEffectsCanBeTurnedOffInSettings() {
    let app = XCUIApplication()
    app.launch()

    app.buttons["その他"].tap()
    app.buttons["設定"].tap()
    let toggle = app.switches["sound-effects-toggle"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    XCTAssertEqual(toggle.value as? String, "1")
    toggle.switches.firstMatch.tap()
    XCTAssertEqual(toggle.value as? String, "0")
    toggle.switches.firstMatch.tap()
    XCTAssertEqual(toggle.value as? String, "1")
    app.buttons["close-settings"].tap()
    XCTAssertTrue(app.buttons["board-square-9a"].waitForExistence(timeout: 5))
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
    XCTAssertTrue(promoteButton.isHittable)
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

  @MainActor
  func testBoardAndWorkspacePanelsStayReachableAfterRotation() {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = XCUIApplication()
    app.launch()

    let top = app.buttons["board-square-9a"]
    let bottom = app.buttons["board-square-1i"]
    XCTAssertTrue(top.waitForExistence(timeout: 5))
    XCTAssertTrue(top.isHittable && bottom.isHittable)
    XCTAssertGreaterThan(bottom.frame.maxX - top.frame.minX, app.frame.width * 0.93)

    XCUIDevice.shared.orientation = .landscapeLeft
    let landscape = XCTNSPredicateExpectation(
      predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: nil)
    wait(for: [landscape], timeout: 5)

    XCTAssertTrue(top.isHittable && bottom.isHittable)
    XCTAssertGreaterThan(bottom.frame.maxY - top.frame.minY, app.frame.height * 0.8)
    XCTAssertTrue(app.buttons["action-more"].isHittable)

    if app.buttons["go-to-latest"].exists {
      XCTAssertTrue(app.buttons["go-to-latest"].isHittable)
      XCTAssertTrue(app.buttons["start-analysis"].isHittable)
    } else {
      for (panel, action) in [
        ("steps", "go-to-latest"), ("analysis", "start-analysis"), ("shelf", "new-record"),
      ] {
        app.buttons["workspace-panel-\(panel)"].tap()
        XCTAssertTrue(app.buttons[action].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[action].isHittable)
        app.buttons["close-workspace-panel"].tap()
      }
    }
  }
}
