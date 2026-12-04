import XCTest

/// End-to-end against the real home JSON API. Runs only when `USI_JSON_API_URL` and
/// `USI_JSON_API_TOKEN` are set for the test runner (never in CI). The token reaches the app
/// through its launch environment, not `typeText`, so it never lands in XCTest activity logs.
/// The server allows one session at a time, so run these one by one
/// (`simless test ui --jobs 1 UsiShogiUITests/RealEngineAPIUITests`).
final class RealEngineAPIUITests: XCTestCase {
  private var address = ""
  private var token = ""
  private var engine = ""

  override func setUpWithError() throws {
    continueAfterFailure = false
    let environment = ProcessInfo.processInfo.environment
    guard let address = environment["USI_JSON_API_URL"],
      let token = environment["USI_JSON_API_TOKEN"]
    else { throw XCTSkip("USI_JSON_API_URL and USI_JSON_API_TOKEN are not set") }
    self.address = address
    self.token = token
    engine = environment["USI_JSON_API_ENGINE"] ?? "YaneuraOu"
  }

  @MainActor
  func testRealAnalysisShowsMultiPV() {
    let app = launchWithToken()
    openAnalysis(app)
    connect(app, url: address, token: "", engine: engine, timeout: 20)
    tapStartAnalysis(app)
    for line in 1...3 {
      XCTAssertTrue(
        app.descendants(matching: .any)["analysis-candidate-\(line)"].waitForExistence(timeout: 30),
        "candidate \(line)")
    }
    app.buttons["検討を停止"].tap()
  }

  @MainActor
  func testRealGameEngineRepliesToHumanMove() {
    let app = launchWithToken()
    openAnalysis(app)
    connect(app, url: address, token: "", engine: engine, timeout: 20)
    startGame(app, opponent: "エンジンが後手")
    closePanel(app)
    XCTAssertTrue(app.staticTexts["対局中"].waitForExistence(timeout: 30), "engine ready")
    play(app, "7g", "7f")
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 60), "engine reply")
    abortGame(app)
  }

  @MainActor
  func testRealGameStartsRightAfterAnalysis() {
    let app = launchWithToken()
    openAnalysis(app)
    connect(app, url: address, token: "", engine: engine, timeout: 20)
    tapStartAnalysis(app)
    XCTAssertTrue(
      app.descendants(matching: .any)["analysis-candidate-1"].waitForExistence(timeout: 30))
    startGame(app, opponent: "エンジンが後手")
    closePanel(app)
    XCTAssertTrue(app.staticTexts["対局中"].waitForExistence(timeout: 30), "engine ready")
    play(app, "7g", "7f")
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 60), "engine reply")
    abortGame(app)
  }

  @MainActor
  private func launchWithToken() -> XCUIApplication {
    launch(arguments: [], environment: ["UI_TEST_API_TOKEN": token])
  }

  @MainActor
  private func abortGame(_ app: XCUIApplication) {
    app.buttons["対局操作"].tap()
    app.buttons["中断"].tap()
    app.buttons["中断する"].tap()
  }
}
