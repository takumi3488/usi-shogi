import XCTest

/// User flows against the in-app stand-in for the home JSON API (`--ui-test-fake-engine`):
/// connecting, analysis, and games. Runs on iPhone and iPad (`simless test ui --device iphone,ipad`).
final class EngineFlowUITests: XCTestCase {
  override func setUp() {
    continueAfterFailure = false
  }

  @MainActor
  func testAnalysisStartsAfterFetchingEnginesAndShowsMultiPV() {
    let app = launch()
    openAnalysis(app)
    connect(app)
    tapStartAnalysis(app)

    for line in 1...3 {
      XCTAssertTrue(
        app.descendants(matching: .any)["analysis-candidate-\(line)"].waitForExistence(timeout: 5),
        "candidate \(line)")
    }
    let text = candidateText(app, 1)
    XCTAssertTrue(text.contains("▲"), "candidates must use kifu notation, got: \(text)")
    XCTAssertFalse(text.contains("△"), "the collapsed card shows only the first move")
    XCTAssertNil(
      text.range(of: #"\d[a-i]\d[a-i]"#, options: .regularExpression),
      "USI notation must not appear in candidates, got: \(text)")
  }

  @MainActor
  func testStartAnalysisButtonIsVisibleWithoutExpandingSettings() {
    let app = launch()
    openAnalysis(app)
    let start = app.buttons["start-analysis"]
    XCTAssertTrue(start.waitForExistence(timeout: 5))
    XCTAssertTrue(start.isHittable)
    XCTAssertTrue(start.isEnabled)
  }

  @MainActor
  func testAnalysisFollowsMovesPlayedOnTheBoard() {
    let app = launch()
    openAnalysis(app)
    connect(app)
    tapStartAnalysis(app)
    XCTAssertTrue(
      app.descendants(matching: .any)["analysis-candidate-1"].waitForExistence(timeout: 5))
    let before = candidateText(app, 1)
    closePanel(app)

    play(app, "7g", "7f")
    XCTAssertTrue(app.staticTexts["1手目"].waitForExistence(timeout: 5))

    openAnalysis(app)
    var after = ""
    for _ in 0..<25 {
      after = candidateText(app, 1)
      if !after.isEmpty && after != before { break }
      usleep(200_000)
    }
    XCTAssertNotEqual(after, before, "candidates must follow the new position")
    XCTAssertFalse(after.isEmpty)
  }

  @MainActor
  func testStoppingAnalysisLetsItStartAgain() {
    let app = launch()
    openAnalysis(app)
    connect(app)
    tapStartAnalysis(app)
    XCTAssertTrue(
      app.descendants(matching: .any)["analysis-candidate-1"].waitForExistence(timeout: 5))

    app.buttons["検討を停止"].tap()
    tapStartAnalysis(app)
    XCTAssertTrue(
      app.descendants(matching: .any)["analysis-candidate-1"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testHumanVersusEngineGameAcceptsMovesAndEngineReplies() {
    let app = launch()
    openAnalysis(app)
    connect(app)
    startGame(app, opponent: "エンジンが後手")
    closePanel(app)

    XCTAssertTrue(app.descendants(matching: .any)["live-game-bar"].waitForExistence(timeout: 5))
    play(app, "7g", "7f")
    XCTAssertTrue(app.staticTexts["2手目"].waitForExistence(timeout: 5), "engine reply")
    XCTAssertTrue(app.staticTexts["先手番"].exists)
  }

  @MainActor
  func testGameWithPromotionCaptureAndDrop() {
    let app = launch()
    openAnalysis(app)
    startGame(app, opponent: "人間同士")
    closePanel(app)

    play(app, "7g", "7f")
    play(app, "3c", "3d")
    play(app, "8h", "2b")
    let promote = app.buttons["promote-yes"]
    XCTAssertTrue(promote.waitForExistence(timeout: 5))
    promote.tap()
    XCTAssertTrue(app.staticTexts["3手目"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["board-square-2b"].label.contains("馬"))
    play(app, "3a", "2b")
    XCTAssertTrue(app.staticTexts["4手目"].waitForExistence(timeout: 5))

    let bishop = app.buttons["hand-sente-bishop"]
    XCTAssertTrue(bishop.waitForExistence(timeout: 5))
    bishop.tap()
    app.buttons["board-square-5e"].tap()
    XCTAssertTrue(app.staticTexts["5手目"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["board-square-5e"].label.contains("角"))
  }

  @MainActor
  func testIPadLandscapeShowsBoardMovesAndCandidatesTogether() throws {
    // 候補を即座に出すフィクスチャ。回転を先に済ませてから起動し、回転途中の描画を避ける。
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-fake-engine", "--simless-analysis"]
    app.launch()
    defer { XCUIDevice.shared.orientation = .portrait }

    // 横置きで広さが足りる端末（iPad）だけ。狭い端末では検討欄はシート方式なので skip。
    let inlineAnalysis = app.scrollViews["analysis-panel"]
    guard inlineAnalysis.waitForExistence(timeout: 5) else {
      throw XCTSkip("narrow layout: analysis panel is a sheet, not inline")
    }

    // 手順に手が入るよう 2 手指す。候補は局面に追随する。
    play(app, "7g", "7f")
    play(app, "3c", "3d")

    // 盤・手順・候補が同時に見える（シートを開かずに全部存在し、実際にヒットできる）。
    XCTAssertTrue(
      app.descendants(matching: .any)["analysis-candidate-1"].waitForExistence(timeout: 10),
      "candidates visible inline")
    let boardSquare = app.buttons["board-square-5i"]
    let candidateToggle = app.buttons["analysis-candidate-toggle-1"]
    XCTAssertTrue(boardSquare.isHittable, "board visible")
    XCTAssertTrue(candidateToggle.isHittable, "candidates visible")
    // 候補は盤の右の欄に並ぶ（盤と重ならない）。
    XCTAssertGreaterThan(
      candidateToggle.frame.minX, boardSquare.frame.minX,
      "candidates are beside the board, not under it")
    // 高さが足りる画面では手順も同じ欄に並ぶ。低い画面では「手順」ボタンに畳まれる。
    if !app.buttons["workspace-panel-steps"].exists {
      let firstNode = app.buttons["record-node-1"]
      XCTAssertTrue(firstNode.isHittable, "move list visible")
      XCTAssertEqual(candidateToggle.frame.minX, firstNode.frame.minX, accuracy: 40)
    }

    XCUIDevice.shared.orientation = .portrait
  }

  @MainActor
  func testWideLayoutShowsSelectedLineBesideBoard() throws {
    // 横置きで盤と検討を並べる画面（iPad mini の横置き 1133×744 など、Duo の見開きに近い大きさ）で、
    // 候補を選ぶと読み筋が盤・評価値と同じ画面に出て、別の候補で切り替わる。
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-fake-engine", "--simless-analysis"]
    app.launch()
    defer { XCUIDevice.shared.orientation = .portrait }

    guard app.scrollViews["analysis-panel"].waitForExistence(timeout: 5) else {
      throw XCTSkip("narrow layout: analysis panel is a sheet, not inline")
    }
    let first = app.buttons["analysis-candidate-toggle-1"]
    XCTAssertTrue(first.waitForExistence(timeout: 10))
    // スクロールせずに最初の候補が画面内にある（tap の自動スクロールに頼らない）。
    let screen = app.windows.firstMatch.frame
    XCTAssertTrue(
      screen.contains(first.frame), "first candidate on screen without scrolling: \(first.frame)")
    first.tap()
    let firstLine = app.staticTexts["analysis-candidate-line-1"]
    XCTAssertTrue(firstLine.waitForExistence(timeout: 5))
    XCTAssertTrue(firstLine.isHittable, "selected line visible")
    XCTAssertTrue(app.buttons["board-square-5i"].isHittable, "board visible with the line")
    XCTAssertTrue(
      first.label.contains("+100、先手基準の評価、プラス100cpで先手有利"),
      "score shown with the candidate: \(first.label)")

    let second = app.buttons["analysis-candidate-toggle-2"]
    XCTAssertTrue(second.isHittable, "next candidate still on screen")
    second.tap()
    XCTAssertTrue(app.staticTexts["analysis-candidate-line-2"].waitForExistence(timeout: 5))
    XCTAssertFalse(firstLine.exists, "switching closes the previous line")
    XCTAssertFalse(app.buttons["close-workspace-panel"].exists, "no sheet covers the board")
  }

  @MainActor
  func testWideLayoutGivesAnalysisMoreHeightThanMoveList() throws {
    // 手順を並べるワイド表示（iPad の横置きなど）で、手順の欄は高さを抑え、
    // 検討（候補・評価値・読み筋）のほうが広く使える（e5615「手順欄大きすぎる」）。
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-fake-engine", "--simless-analysis"]
    app.launch()
    defer { XCUIDevice.shared.orientation = .portrait }

    guard app.scrollViews["analysis-panel"].waitForExistence(timeout: 5) else {
      throw XCTSkip("narrow layout: analysis panel is a sheet, not inline")
    }
    let latest = app.buttons["go-to-latest"]
    guard latest.waitForExistence(timeout: 5) else {
      throw XCTSkip("short wide screen: move list folded into the steps panel")
    }
    let status = app.staticTexts["analysis-status"]
    XCTAssertTrue(app.buttons["analysis-candidate-toggle-1"].waitForExistence(timeout: 10))
    let bottom = app.windows.firstMatch.frame.maxY
    let moveListHeight = status.frame.minY - latest.frame.minY
    let analysisHeight = bottom - status.frame.minY
    XCTAssertGreaterThan(
      analysisHeight, moveListHeight,
      "analysis \(analysisHeight)pt should exceed move list \(moveListHeight)pt")

    // 手順の操作は変わらず使える: 一手指すと一覧に載り、前へ・次へで行き来できる。
    play(app, "7g", "7f")
    let firstNode = app.buttons["record-node-1"]
    XCTAssertTrue(firstNode.waitForExistence(timeout: 5))
    XCTAssertTrue(firstNode.isHittable, "move row visible in the compact list")
    app.buttons["step-back"].tap()
    XCTAssertTrue(app.buttons["step-forward"].isEnabled, "stepped back to the start")
    app.buttons["step-forward"].tap()
    XCTAssertFalse(app.buttons["step-forward"].isEnabled, "back at the latest move")

    // 候補の選択と切り替えも同じ画面で成立する。
    let first = app.buttons["analysis-candidate-toggle-1"]
    XCTAssertTrue(first.waitForExistence(timeout: 10))
    first.tap()
    XCTAssertTrue(app.staticTexts["analysis-candidate-line-1"].waitForExistence(timeout: 5))
    app.buttons["analysis-candidate-toggle-2"].tap()
    XCTAssertTrue(app.staticTexts["analysis-candidate-line-2"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["close-workspace-panel"].exists, "no sheet covers the board")
  }
}
