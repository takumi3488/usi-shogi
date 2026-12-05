import XCTest

/// 検討の候補カードの展開・切り替えと、対局操作のタップ領域の大きさ。
final class CandidateExpandUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testTappingCandidateExpandsReadingLineAndSwitches() {
    let app = launch()
    openAnalysis(app)
    connect(app)
    tapStartAnalysis(app)
    XCTAssertTrue(
      app.descendants(matching: .any)["analysis-candidate-1"].waitForExistence(timeout: 5))

    // たたんだ状態では読み筋は出ず、次の1手が符号で出る。
    XCTAssertFalse(app.staticTexts["analysis-candidate-line-1"].exists)
    let toggle1 = app.buttons["analysis-candidate-toggle-1"]
    XCTAssertTrue(
      toggle1.label.contains("▲"), "collapsed card shows the first move: \(toggle1.label)")

    // 選ぶと読み筋が展開する。
    toggle1.tap()
    let line1 = app.staticTexts["analysis-candidate-line-1"]
    XCTAssertTrue(line1.waitForExistence(timeout: 3))
    XCTAssertTrue(
      line1.label.contains("△"), "reading line continues past the first move: \(line1.label)")

    // 別の候補で切り替わる。
    app.buttons["analysis-candidate-toggle-2"].tap()
    XCTAssertTrue(app.staticTexts["analysis-candidate-line-2"].waitForExistence(timeout: 3))
    let gone = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "exists == false"), object: line1)
    XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 3), .completed, "only one card expands")

    // もう一度タップで閉じる。
    app.buttons["analysis-candidate-toggle-2"].tap()
    let gone2 = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "exists == false"),
      object: app.staticTexts["analysis-candidate-line-2"])
    XCTAssertEqual(XCTWaiter.wait(for: [gone2], timeout: 3), .completed)
  }

  @MainActor
  func testExpansionFollowsTheMoveWhenSlotsReorder() {
    let app = launch(arguments: ["--ui-test-fake-engine", "--ui-test-fake-engine-refresh"])
    openAnalysis(app)
    connect(app)
    tapStartAnalysis(app)
    XCTAssertTrue(
      app.descendants(matching: .any)["analysis-candidate-1"].waitForExistence(timeout: 5))

    // 最初の候補 1（▲９六歩）を展開する。
    app.buttons["analysis-candidate-toggle-1"].tap()
    XCTAssertTrue(app.staticTexts["analysis-candidate-line-1"].waitForExistence(timeout: 3))

    // 偽エンジンは 1 秒後に MultiPV の枠を逆順で再送する。▲９六歩は枠 3 に移るので、
    // 展開は枠ではなく手に追随して候補 3 に移り、候補 1 は閉じる。
    let line3 = app.staticTexts["analysis-candidate-line-3"]
    XCTAssertTrue(
      line3.waitForExistence(timeout: 12), "expansion must follow the move to its new slot")
    XCTAssertTrue(
      line3.label.hasPrefix("▲９六歩"), "the same move stays expanded: \(line3.label)")
    XCTAssertFalse(app.staticTexts["analysis-candidate-line-1"].exists)
  }

  @MainActor
  func testGameActionControlsAreAtLeast44pt() {
    let app = launch()
    openAnalysis(app)
    connect(app)
    startGame(app, opponent: "エンジンが後手")
    let close = app.buttons["close-workspace-panel"]
    if close.exists { close.tap() }

    let menu = app.buttons["game-actions-menu"]
    XCTAssertTrue(menu.waitForExistence(timeout: 10), "game actions menu")
    XCTAssertGreaterThanOrEqual(menu.frame.height, 44, "menu tap target height")
    XCTAssertGreaterThanOrEqual(menu.frame.width, 44, "menu tap target width")

    menu.tap()
    let resign = app.buttons["投了"]
    XCTAssertTrue(resign.waitForExistence(timeout: 3), "resign menu item")
    resign.tap()

    let confirm = app.buttons["confirm-game-action"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 3), "confirmation button")
    XCTAssertGreaterThanOrEqual(confirm.frame.height, 44, "confirm tap target height")
    let cancel = app.buttons["cancel-game-action"]
    XCTAssertGreaterThanOrEqual(cancel.frame.height, 44, "cancel tap target height")
    cancel.tap()
    XCTAssertTrue(menu.waitForExistence(timeout: 3), "menu still there after cancel")
  }
}
