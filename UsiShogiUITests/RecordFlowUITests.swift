import XCTest

/// Record loading, replay, and reviewing a live game (`simless test ui --device iphone,ipad`).
final class RecordFlowUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testSampleRecordReplaysFromMoveList() {
    let app = launch(arguments: [])
    app.buttons["action-more"].tap()
    app.buttons["サンプル"].tap()
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 5))

    openPanel(app, "手順")
    let second = app.buttons["record-node-2"]
    XCTAssertTrue(second.waitForExistence(timeout: 5))
    second.tap()
    closePanel(app)
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 5))
    app.buttons["action-forward"].tap()
    XCTAssertTrue(app.staticTexts["3手目"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testBrokenRecordErrorDoesNotBlockOpeningAnother() {
    let app = launch(arguments: ["--simless-error-shelf"])
    openPanel(app, "棋譜棚")
    let broken = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "broken.kifu"))
      .firstMatch
    XCTAssertTrue(broken.waitForExistence(timeout: 5))
    broken.tap()
    let sample = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "サンプル棋譜.kifu"))
      .firstMatch
    XCTAssertTrue(sample.waitForExistence(timeout: 5))
    sample.tap()
    closePanel(app)
    XCTAssertTrue(app.staticTexts["0手目"].waitForExistence(timeout: 5))
    app.buttons["action-forward"].tap()
    XCTAssertTrue(app.staticTexts["1手目"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testRemoteEngineErrorDoesNotBlockOpeningAndReplayingRecord() {
    // 自宅 API につながらない（接続拒否）状態でも、棋譜を開いて再生できる。
    let app = launch(arguments: [])
    openAnalysis(app)
    revealSetup(app)
    let url = app.textFields["remote-url-field"]
    url.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
    if let current = url.value as? String, !current.isEmpty, current != url.placeholderValue {
      url.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
    }
    url.typeText("https://localhost:1\n")
    app.buttons["エンジン一覧を取得"].tap()
    XCTAssertTrue(
      app.staticTexts["engine-connection-message"].waitForExistence(timeout: 15),
      "the connection failure is shown")

    closePanel(app)
    app.buttons["action-more"].tap()
    app.buttons["サンプル"].tap()
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 5))
    app.buttons["action-back"].tap()
    XCTAssertTrue(app.staticTexts["4手目"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testReviewingEarlierMoveDuringGameAndReturning() {
    let app = launch()
    openAnalysis(app)
    startGame(app, opponent: "人間同士")
    closePanel(app)
    play(app, "7g", "7f")
    play(app, "3c", "3d")
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 5))

    app.buttons["action-back"].tap()
    XCTAssertTrue(app.staticTexts["1手目"].waitForExistence(timeout: 5))
    let back = app.buttons["return-to-game"]
    XCTAssertTrue(back.waitForExistence(timeout: 5))
    back.tap()
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 5))
    play(app, "2g", "2f")
    XCTAssertTrue(app.staticTexts["3手目"].waitForExistence(timeout: 5))
  }

  @MainActor
  private func openPanel(_ app: XCUIApplication, _ title: String) {
    let button = app.buttons[title].firstMatch
    XCTAssertTrue(button.waitForExistence(timeout: 5))
    button.tap()
  }
}
