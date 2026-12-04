import XCTest

final class GameInputFeedbackUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testEngineThinkingExplainsInputAndAllowsMoveAfterReply() {
    // A long think keeps the engine's turn open however slow the runner's taps are.
    let app = launch(
      arguments: ["--ui-test-fake-engine", "--ui-test-fake-engine-think-ms", "15000"])
    XCTAssertTrue(app.buttons["board-square-5i"].waitForExistence(timeout: 30))
    openAnalysis(app)
    connect(app)
    startGame(app, opponent: "エンジンが先手")
    closePanelForDelayedEngine(app)

    XCTAssertTrue(app.staticTexts["エンジン思考中"].waitForExistence(timeout: 5))
    app.buttons["board-square-3c"].tap()
    XCTAssertTrue(app.staticTexts["エンジンの手番です"].waitForExistence(timeout: 5))
    captureScreenshot(app, named: "engine-thinking-input-feedback")
    XCTAssertTrue(app.staticTexts["1手目"].waitForExistence(timeout: 30), "engine's opening move")
    let notice = app.staticTexts["エンジンの手番です"]
    let cleared = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "exists == false"), object: notice)
    XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 5), .completed, "stale notice")
    play(app, "3c", "3d")
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 5), "human move after reply")
  }

  @MainActor
  func testPreparingEngineExplainsInputAndDoesNotSelectOrSubmit() {
    // A long preparation keeps the engine preparing however slow the runner's taps are.
    let app = launch(arguments: [
      "--ui-test-fake-engine", "--ui-test-fake-engine-ready-ms", "15000",
    ])
    XCTAssertTrue(app.buttons["board-square-5i"].waitForExistence(timeout: 30))
    openAnalysis(app)
    connect(app)
    startGame(app, opponent: "エンジンが後手")
    closePanelForDelayedEngine(app)

    XCTAssertTrue(app.staticTexts["エンジンの準備中"].waitForExistence(timeout: 5))
    captureScreenshot(app, named: "engine-preparing-status")
    XCTAssertTrue(app.staticTexts["0手目"].exists)
    play(app, "7g", "7f")
    XCTAssertTrue(
      app.staticTexts["エンジンの準備ができるまでお待ちください"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["board-square-7g"].label.contains("選択中"))
    XCTAssertTrue(app.staticTexts["0手目"].exists)

    captureScreenshot(app, named: "engine-preparing-input-feedback")

    XCTAssertTrue(app.staticTexts["対局中"].waitForExistence(timeout: 30))
    app.buttons["board-square-7g"].tap()
    XCTAssertTrue(app.buttons["board-square-7g"].label.contains("選択中"))
    app.buttons["board-square-7f"].tap()
    // The fake engine answers within 300 ms, so the board may already show its reply.
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 10), "move and engine reply")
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
