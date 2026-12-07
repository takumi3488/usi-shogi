import XCTest

/// Steps shared by the engine flow tests (fake engine and real home API).
extension XCTestCase {
  @MainActor
  func launch(
    arguments: [String] = ["--ui-test-fake-engine"], environment: [String: String] = [:]
  ) -> XCUIApplication {
    // A rotation test may leave the simulator in landscape; these flows assume portrait.
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launchArguments = arguments
    app.launchEnvironment = environment
    app.launch()
    return app
  }

  /// iPhone and narrow iPad open 検討 as a sheet; the wide iPad layout shows it inline.
  @MainActor
  func openAnalysis(_ app: XCUIApplication) {
    let panel = app.scrollViews["analysis-panel"]
    if !panel.exists {
      app.buttons["検討"].firstMatch.tap()
    }
    XCTAssertTrue(panel.waitForExistence(timeout: 5))
  }

  @MainActor
  func closePanel(_ app: XCUIApplication) {
    let close = app.buttons["close-workspace-panel"]
    if close.exists { close.tap() }
    XCTAssertTrue(app.buttons["board-square-5i"].waitForExistence(timeout: 5))
    let hittable = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "hittable == true"), object: app.buttons["board-square-5i"])
    XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed)
  }

  @MainActor
  func revealSetup(_ app: XCUIApplication) {
    let field = app.textFields["remote-url-field"]
    if !field.exists {
      app.buttons["接続設定"].tap()
    }
    XCTAssertTrue(field.waitForExistence(timeout: 5))
  }

  @MainActor
  func connect(
    _ app: XCUIApplication, url address: String = "https://engine.example",
    token secret: String = "test-token", engine: String = "テスト用エンジン", timeout: TimeInterval = 5
  ) {
    revealSetup(app)
    let url = app.textFields["remote-url-field"]
    // The app remembers the last address; replace it rather than typing into the middle.
    url.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
    if let current = url.value as? String, !current.isEmpty, current != url.placeholderValue {
      url.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
    }
    url.typeText(address)
    if secret.isEmpty {
      url.typeText("\n")
    } else {
      let token = app.secureTextFields["remote-token-field"]
      token.tap()
      // Return closes the keyboard so the controls below stay reachable on a real iPhone.
      token.typeText(secret + "\n")
    }
    app.buttons["エンジン一覧を取得"].tap()
    XCTAssertTrue(
      app.buttons.containing(NSPredicate(format: "label CONTAINS %@", engine)).firstMatch
        .waitForExistence(timeout: timeout)
        || app.staticTexts[engine].waitForExistence(timeout: 1),
      "engine list")
  }

  @MainActor
  func tapStartAnalysis(_ app: XCUIApplication) {
    let start = app.buttons["start-analysis"]
    XCTAssertTrue(start.waitForExistence(timeout: 5))
    scrollUntilHittable(start, in: app)
    start.tap()
  }

  @MainActor
  func startGame(_ app: XCUIApplication, opponent: String) {
    let analysisClose = app.buttons["close-workspace-panel"]
    if analysisClose.exists { analysisClose.tap() }

    let gamePanel = app.buttons["workspace-panel-game"]
    XCTAssertTrue(gamePanel.waitForExistence(timeout: 5))
    gamePanel.tap()

    let picker = app.buttons.containing(
      NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "人間同士", "エンジンが")
    ).firstMatch
    scrollUntilHittable(picker, in: app)
    picker.tap()
    app.buttons[opponent].firstMatch.tap()
    let start = app.buttons["start-game"]
    scrollUntilHittable(start, in: app)
    start.tap()
  }

  @MainActor
  func play(_ app: XCUIApplication, _ from: String, _ to: String) {
    app.buttons["board-square-\(from)"].tap()
    app.buttons["board-square-\(to)"].tap()
  }

  @MainActor
  func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
    let gamePanel = app.scrollViews["game-panel"]
    let analysisPanel = app.scrollViews["analysis-panel"]
    let panel = gamePanel.exists ? gamePanel : analysisPanel
    for _ in 0..<5 where !element.isHittable {
      if panel.exists { panel.swipeUp() }
    }
    XCTAssertTrue(element.isHittable, "\(element) is not reachable")
  }

  /// The texts inside one candidate row (first move, evaluation, principal variation, depth).
  @MainActor
  func candidateText(_ app: XCUIApplication, _ line: Int) -> String {
    app.descendants(matching: .any)["analysis-candidate-\(line)"].staticTexts
      .allElementsBoundByIndex.map(\.label).joined(separator: " ")
  }
}
