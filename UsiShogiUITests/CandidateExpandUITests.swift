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
    XCTAssertTrue(
      toggle1.label.contains("+100、先手基準の評価、プラス100cpで先手有利"),
      "collapsed card speaks the sente-based score: \(toggle1.label)")
    XCTAssertGreaterThanOrEqual(toggle1.frame.height, 44, "candidate tap target height")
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

    // 偽エンジンは MultiPV の枠を 2 秒ごとに逆順と正順で交互に再送する。
    // 候補 1 の手を読んでから展開し、その手が逆順で枠 3 に回ったときも
    // 展開が枠ではなく手に追随して候補 3 に出ることを確かめる。
    // 再送は繰り返し届くので、展開の操作がどのタイミングでも必ず後続の再送で検証できる。
    let toggle = app.buttons["analysis-candidate-toggle-1"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    // トグルの label は候補手に評価表示が続く形なので、空白とカンマで区切って手だけを取り出す。
    let move =
      toggle.label.components(separatedBy: .whitespaces).first?
      .trimmingCharacters(in: CharacterSet(charactersIn: ",")) ?? ""
    XCTAssertFalse(move.isEmpty, "toggle label carries the first move: \(toggle.label)")
    toggle.tap()

    // 逆順のあいだだけ枠 3 に来るので、存在と先頭の手を順にポーリングして確かめる。
    let line3 = app.staticTexts["analysis-candidate-line-3"]
    let deadline = Date().addingTimeInterval(15)
    var followed = false
    while Date() < deadline, !followed {
      followed = line3.exists && line3.label.hasPrefix(move)
      if !followed { Thread.sleep(forTimeInterval: 0.5) }
    }
    XCTAssertTrue(
      followed, "expansion must follow the move \(move) to its new slot, got \(line3.label)")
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
