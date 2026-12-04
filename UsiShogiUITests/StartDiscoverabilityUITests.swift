import XCTest

/// Start entry points should be easy to find, and their effects visible on the board.
final class StartDiscoverabilityUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testStartingAnalysisWithoutConnectionExplainsWhatIsMissingInPanel() {
    let app = launch(arguments: [
      "--ui-test-fake-engine", "-remote-engine-address", "", "-remote-engine-profile", "",
    ])
    openAnalysis(app)
    attachScreenshot(app, named: "analysis-before-start")
    tapStartAnalysis(app)
    let hint = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "URL"))
      .firstMatch
    XCTAssertTrue(hint.waitForExistence(timeout: 5))
    XCTAssertTrue(hint.isHittable, "the reason must be visible where the user tapped")
    attachScreenshot(app, named: "analysis-start-error")
  }

  @MainActor
  func testGameCanBeStartedAndPlayedFromGamePanel() {
    let app = launch()
    let gamePanel = app.buttons["workspace-panel-game"]
    XCTAssertTrue(gamePanel.waitForExistence(timeout: 5))
    gamePanel.tap()
    attachScreenshot(app, named: "game-panel-before-start")

    let start = app.buttons["start-game"]
    XCTAssertTrue(start.waitForExistence(timeout: 5))
    start.tap()

    let square = app.buttons["board-square-7g"]
    XCTAssertTrue(square.waitForExistence(timeout: 5))
    let hittable = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "hittable == true"), object: square)
    XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed)
    play(app, "7g", "7f")
    XCTAssertTrue(app.staticTexts["1手目"].waitForExistence(timeout: 5))
    attachScreenshot(app, named: "game-board-after-move")
  }

  @MainActor
  func testGameEntryExistsOnMainScreen() {
    let app = launch()
    let gamePanel = app.buttons["workspace-panel-game"]
    XCTAssertTrue(gamePanel.waitForExistence(timeout: 5))
    XCTAssertTrue(gamePanel.isHittable)
    attachScreenshot(app, named: "game-entry-main-screen")
  }

  @MainActor
  private func attachScreenshot(_ app: XCUIApplication, named name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
