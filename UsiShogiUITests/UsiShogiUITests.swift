import XCTest

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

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
    waitForHittable(toggle)
    guard let initial = toggle.value as? String else {
      XCTFail("sound effects toggle has no value")
      return
    }
    let inverted = initial == "1" ? "0" : "1"
    let control = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
    control.tap()
    waitForValue(inverted, in: toggle)
    control.tap()
    waitForValue(initial, in: toggle)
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

  @MainActor
  func testRemoteTokenFieldStaysVisibleAboveKeyboard() {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = XCUIApplication()
    app.launch()

    openAnalysisPanel(app)
    expandEngineSetup(app)
    let token = remoteTokenInput(app)
    XCTAssertTrue(token.waitForExistence(timeout: 5))
    token.tap()

    let keyboard = app.keyboards.element
    XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
    XCTAssertTrue(token.isHittable)
    XCTAssertLessThan(token.frame.maxY, keyboard.frame.minY)
  }

  @MainActor
  func testPositionInputAndPasteControlStayVisibleAboveKeyboard() {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = XCUIApplication()
    app.launch()

    openAnalysisPanel(app)
    expandEngineSetup(app)
    let field = positionInput(app)
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    scrollAnalysisPanelUntilVisible(field, app: app)
    field.tap()

    let keyboard = app.keyboards.element
    XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
    XCTAssertTrue(field.isHittable)
    XCTAssertLessThan(field.frame.maxY, keyboard.frame.minY)
    let paste = app.buttons["paste-position"]
    XCTAssertTrue(paste.exists)
    XCTAssertTrue(paste.isHittable)
    XCTAssertLessThan(paste.frame.maxY, keyboard.frame.minY)
  }

  @MainActor
  func testPasteButtonFillsPositionInput() {
    let pasted = "lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1"
    let previousPasteboard = pasteboardString
    defer { pasteboardString = previousPasteboard }
    pasteboardString = pasted
    let app = XCUIApplication()
    app.launch()

    openAnalysisPanel(app)
    let field = positionInput(app)
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    let paste = app.buttons["paste-position"]
    XCTAssertTrue(paste.waitForExistence(timeout: 5))
    XCTAssertTrue(paste.isHittable)
    paste.tap()
    // 貼り付けは非同期なので、反映を待ってから確かめる。
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", pasted), object: field)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
  }

  @MainActor
  private func openAnalysisPanel(_ app: XCUIApplication) {
    if !app.scrollViews["analysis-panel"].exists {
      let panelButton = app.buttons["workspace-panel-analysis"]
      if panelButton.exists {
        panelButton.tap()
      } else {
        app.buttons["検討"].tap()
      }
    }
    XCTAssertTrue(app.scrollViews["analysis-panel"].waitForExistence(timeout: 5))
  }

  @MainActor
  private func expandEngineSetup(_ app: XCUIApplication) {
    guard !remoteTokenInput(app).exists else { return }
    app.buttons["接続設定"].tap()
    XCTAssertTrue(remoteTokenInput(app).waitForExistence(timeout: 5))
  }

  @MainActor
  private func remoteTokenInput(_ app: XCUIApplication) -> XCUIElement {
    app.secureTextFields["remote-token-field"]
  }

  @MainActor
  private func positionInput(_ app: XCUIApplication) -> XCUIElement {
    app.textFields["position-import-field"]
  }

  @MainActor
  private func scrollAnalysisPanelUntilVisible(_ element: XCUIElement, app: XCUIApplication) {
    let scroll = app.scrollViews["analysis-panel"]
    for _ in 0..<4 {
      if element.isHittable { break }
      scroll.swipeUp()
    }
  }

  @MainActor
  private func waitForHittable(_ element: XCUIElement) {
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "hittable == true"), object: element)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 2), .completed)
  }

  @MainActor
  private func waitForValue(_ value: String, in element: XCUIElement) {
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", value), object: element)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 2), .completed)
  }
}

/// simless runs this target as a macOS test runner, so the general pasteboard is AppKit's there.
private var pasteboardString: String? {
  get {
    #if canImport(UIKit)
      UIPasteboard.general.string
    #else
      NSPasteboard.general.string(forType: .string)
    #endif
  }
  set {
    #if canImport(UIKit)
      UIPasteboard.general.string = newValue
    #else
      NSPasteboard.general.clearContents()
      if let newValue { NSPasteboard.general.setString(newValue, forType: .string) }
    #endif
  }
}
