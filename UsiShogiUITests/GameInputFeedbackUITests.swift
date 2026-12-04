import XCTest

final class GameInputFeedbackUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testEngineThinkingExplainsInputAndAllowsMoveAfterReply() {
    // Leave time for Simulator accessibility taps during the engine search.
    let app = launch(
      arguments: ["--ui-test-fake-engine", "--ui-test-fake-engine-think-ms", "5000"])
    XCTAssertTrue(app.buttons["board-square-5i"].waitForExistence(timeout: 15))
    openAnalysis(app)
    connect(app)
    startGame(app, opponent: "エンジンが先手")
    closePanelForDelayedEngine(app)

    XCTAssertTrue(app.staticTexts["エンジン思考中"].waitForExistence(timeout: 2))
    app.buttons["board-square-3c"].tap()
    XCTAssertTrue(app.staticTexts["エンジンの手番です"].waitForExistence(timeout: 2))
    captureScreenshot(app, named: "engine-thinking-input-feedback")
    XCTAssertTrue(app.staticTexts["1手目"].waitForExistence(timeout: 12), "engine's opening move")
    play(app, "3c", "3d")
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 5), "human's first move")
    XCTAssertTrue(app.staticTexts["3手目"].waitForExistence(timeout: 12), "engine reply")

    play(app, "2c", "2d")
    XCTAssertTrue(app.staticTexts["4手目"].waitForExistence(timeout: 5), "human move after reply")
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 12), "engine's next move")
  }

  @MainActor
  func testPreparingEngineExplainsInputAndDoesNotSelectOrSubmit() {
    let app = launch(
      // Keep both XCTest taps within the preparing window on Simulator.
      arguments: [
        "--ui-test-fake-engine", "--ui-test-fake-engine-ready-ms", "8000",
        "--ui-test-fake-engine-think-ms", "3000",
      ])
    XCTAssertTrue(app.buttons["board-square-5i"].waitForExistence(timeout: 15))
    openAnalysis(app)
    connect(app)
    startGame(app, opponent: "エンジンが後手")
    closePanelForDelayedEngine(app)

    XCTAssertTrue(app.staticTexts["エンジンの準備中"].waitForExistence(timeout: 3))
    captureScreenshot(app, named: "engine-preparing-status")
    XCTAssertTrue(app.staticTexts["0手目"].exists)
    play(app, "7g", "7f")
    XCTAssertTrue(
      app.staticTexts["エンジンの準備ができるまでお待ちください"].waitForExistence(timeout: 2))
    XCTAssertFalse(app.buttons["board-square-7g"].label.contains("選択中"))
    XCTAssertTrue(app.staticTexts["0手目"].exists)

    captureScreenshot(app, named: "engine-preparing-input-feedback")

    XCTAssertTrue(app.staticTexts["対局中"].waitForExistence(timeout: 8))
    app.buttons["board-square-7g"].tap()
    XCTAssertTrue(app.buttons["board-square-7g"].label.contains("選択中"))
    app.buttons["board-square-7f"].tap()
    XCTAssertTrue(app.staticTexts["1手目"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 8), "engine reply")
  }

  @MainActor
  private func captureScreenshot(_ app: XCUIApplication, named name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  @MainActor
  private func closePanelForDelayedEngine(_ app: XCUIApplication) {
    let close = app.buttons["close-workspace-panel"]
    if close.exists { close.tap() }
  }
}
