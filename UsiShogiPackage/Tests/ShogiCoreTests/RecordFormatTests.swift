import Foundation
import Testing

@testable import ShogiCore

struct RecordFormatTests {
  private func fixture(_ name: String) throws -> Data {
    let url = try #require(
      Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
  }

  private func record(_ name: String) throws -> GameRecord {
    try RecordText.parse(fixture(name))
  }

  /// Tree shape with moves, comments, bookmarks and times, for round-trip comparison.
  private func signature(_ record: GameRecord, _ id: RecordNode.ID = GameRecord.rootID) -> String {
    let node = record[id]
    var text: String
    switch node.move {
    case .none: text = "root"
    case .move(let move): text = move.usi
    case .special(let special): text = special.rawValue
    }
    text += "[\(node.comment)|\(node.bookmark)|\(node.timeSpent.map(String.init) ?? "-")]"
    let children = node.children.map { signature(record, $0) }
    return children.isEmpty ? text : text + "(" + children.joined(separator: ",") + ")"
  }

  private func moves(_ record: GameRecord) -> [String] {
    record.mainline.compactMap { id in
      switch record[id].move {
      case .move(let move): move.usi
      case .special(let special): special.rawValue
      case .none: nil
      }
    }
  }

  @Test func japaneseMoveNotationIsAvailableToFeatureClients() throws {
    let parent = GameRecord()[GameRecord.rootID]
    let move = try Move(usi: "7g7f")
    #expect(KIFFormat.japaneseMoveText(move, before: parent) == "７六歩(77)")
  }

  @Test func shiftJISKIFFromKifuForWindowsSteps() throws {
    let record = try record("kifu-for-windows-sjis.kif")
    #expect(record.metadataValue("開始日時") == "2023/07/30 13:28:35")
    #expect(moves(record) == ["2g2f", "8c8d", "2f2e", "8d8e", "6i7h", "4a3b", "resign"])
    // Step forward along the line, then back through parents.
    var id = GameRecord.rootID
    var forward: [String] = []
    while let next = record[id].children.first {
      id = next
      forward.append(record[id].position.sfen)
    }
    var backward: [String] = []
    while let parent = record[id].parent, record[parent].parent != nil {
      id = parent
      backward.append(record[id].position.sfen)
    }
    #expect(Array(forward.dropLast().reversed()) == backward)
  }

  @Test func realGameKeepsCommentAndPosition() throws {
    let record = try record("kubo-comment.kif")
    #expect(record.metadataValue("先手") == "奨励会員")
    #expect(record.metadataValue("後手") == "久保")
    let line = record.mainline
    #expect(line.count == 95)
    #expect(record[line[64]].comment == "4六桂の方が良かった。")
    #expect(
      record[line[64]].position.sfen
        == "l+B5nl/4g1gk1/2b1p2p1/p1p2pp2/3s1P2p/P1P3PP1/1P2PSN1P/2G2GK2/L7L b RSNPrsn2p 65")
  }

  @Test func encodingIsDetectedFromContentNotExtension() throws {
    let utf8 = try record("kifu-for-windows-utf8.kifu")
    #expect(moves(utf8).count == 19)
    let sjisText = try RecordText.decode(fixture("kifu-for-windows-sjis.kif"))
    let utf8Bytes = Data(sjisText.utf8)
    #expect(try moves(RecordText.parse(utf8Bytes)) == moves(record("kifu-for-windows-sjis.kif")))
    let evalComments = try record("eval-comments-sjis.kif")
    #expect(evalComments[evalComments.mainline[2]].comment == "*評価値=80\n\n#評価値=-60")
  }

  @Test func boardDiagramsWithHandicapNamesAndTsumeshogi() throws {
    let handicap = try record("handicap-bod.kif")
    #expect(
      handicap.usiPosition(at: handicap.mainline.last!)
        == "position sfen lnsg1gsnl/1r4k2/p1ppppp1p/7R1/1p7/9/PPPPPPP1P/1BG6/LNS1KGSNL b Pp 1 moves 3i3h 3a2b 7i6h 7a6b 7g7f 8e8f 8g8f 8b8f P*8g 8f8b 6g6f P*2c 2d2h 7c7d 6h6g 6a7b"
    )
    let tsume = try record("tsumeshogi-bod.kif")
    #expect(tsume.initialPosition.sfen == "9/7S1/5P1k1/7pP/6P2/9/2B6/9/9 b 2rb4g3s4n4l14p 1")
  }

  @Test func commentsAndBookmarks() throws {
    let bookmarks = try record("bookmark.kifu")
    #expect(bookmarks[GameRecord.rootID].bookmark == "開始局面")
    #expect(bookmarks[GameRecord.rootID].comment == "開始局面のコメント")
    #expect(bookmarks[bookmarks.mainline[8]].bookmark == "基本図")
    #expect(bookmarks[bookmarks.mainline[25]].comment == "25手目のコメント")
    let multiline = try record("multiline-comment.kifu")
    #expect(
      multiline[GameRecord.rootID].comment
        == "【コメントのテスト】\n\nこの上に空行があります。\nこの行の上に空行はありません。\nこの行のあとに空行があります。\n")
  }

  @Test func variationsRestoreAndRoundTripThroughKIFU() throws {
    let record = try record("variation-sjis.kif")
    let ply3 = record.mainline[3]
    #expect(record[ply3].children.count == 2)
    let branch = record[ply3].children[1]
    #expect(
      record.line(through: branch).compactMap { record[$0].move } == [
        .move(try Move(usi: "7g7f")), .move(try Move(usi: "3c3d")), .move(try Move(usi: "8h2b+")),
        .move(try Move(usi: "8b2b")), .special(.resign),
      ])
    #expect(record[record.mainline[2]].comment == "2手目へのコメント\n2手目へのコメント2")
    #expect(record[record.mainline[1]].timeSpent == 8)

    let written = KIFFormat.write(record)
    #expect(written.contains("変化：4手"))
    let reread = try RecordText.parse(Data(written.utf8))
    #expect(signature(reread) == signature(record))
    #expect(reread.metadata == record.metadata)
  }

  @Test func nestedVariationsRoundTrip() throws {
    var record = GameRecord()
    func add(_ usi: String, _ parent: RecordNode.ID) throws -> RecordNode.ID {
      try record.append(.move(Move(usi: usi)), to: parent)
    }
    let a1 = try add("7g7f", GameRecord.rootID)
    let a2 = try add("3c3d", a1)
    let a3 = try add("2g2f", a2)
    _ = try add("8c8d", a3)
    let b1 = try add("2g2f", GameRecord.rootID)  // variation at ply 1
    let b2 = try add("8c8d", b1)
    _ = try add("2f2e", b2)
    let c3 = try add("7g7f", b2)  // variation at ply 3 inside the ply-1 variation
    _ = try add("8d8e", c3)
    let d2 = try add("8c8d", a1)  // second variation at ply 2 of the main line
    _ = try add("2g2f", d2)
    _ = try add("6c6d", a1)  // third alternative at the same branch point
    record.setComment("\n分岐の検討  \n▲２六歩", at: c3)

    let reread = try KIFFormat.parse(KIFFormat.write(record))
    #expect(signature(reread) == signature(record))
  }

  @Test func optionalNonPromotionIsWrittenAndRead() throws {
    var record = try GameRecord(usiPosition: "position startpos moves 7g7f 3c3d")
    let last = record.mainline.last!
    let bishop = try record.append(.move(Move(usi: "8h2b")), to: last)
    let text = KIFFormat.write(record)
    #expect(text.contains("２二角不成(88)"))
    let reread = try KIFFormat.parse(text)
    #expect(reread[reread.mainline.last!].move == record[bishop].move)
  }

  @Test func csaReadsKifuForWindowsShiftJIS() throws {
    let record = try record("kifu-for-windows-sjis.csa")
    #expect(record.initialPosition.sfen == Position.startpos.sfen)
    #expect(record.metadataValue("開始日時") == "2023/07/30 13:28:35")
    #expect(moves(record).prefix(3) == ["2g2f", "8c8d", "2f2e"])
    #expect(record[record.mainline[1]].timeSpent == 0)
  }

  @Test func csaV22HandicapCommaStatementsAndSpecials() throws {
    let text = """
      V2.2
      N+下手
      N-上手
      $EVENT:研究会
      PI82HI
      -
      -3334FU,T5
      +7776FU,T12
      %TORYO
      """
    let record = try CSAFormat.parse(text)
    #expect(
      record.initialPosition.sfen == "lnsgkgsnl/7b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"
    )
    #expect(moves(record) == ["3c3d", "7g7f", "resign"])
    #expect(record[record.mainline[2]].timeSpent == 12)
    #expect(record.metadataValue("棋戦") == "研究会")
  }

  @Test func csaV3BoardWithHandsAndALRoundTrips() throws {
    let text = """
      V3.0
      P1 *  *  *  *  *  *  * -KE-OU
      P2 *  *  *  *  *  *  *  *  *
      P3 *  *  *  *  *  *  * +TO *
      P4 *  *  *  *  *  *  *  *  *
      P5 *  *  *  *  *  *  *  *  *
      P6 *  *  *  *  *  *  *  *  *
      P7 *  *  *  *  *  *  *  *  *
      P8 *  *  *  *  *  *  *  *  *
      P9 *  *  *  *  * +OU *  *  *
      P+00KI00KI
      P-00AL
      +
      +0012KI
      %TSUMI
      """
    let record = try CSAFormat.parse(text)
    #expect(record.initialPosition.hand(for: .sente).count(of: .gold) == 2)
    #expect(record.initialPosition.hand(for: .gote).count(of: .pawn) == 17)
    #expect(record[record.mainline[1]].position.isCheckmate)
    let reread = try CSAFormat.parse(CSAFormat.write(record))
    #expect(reread.initialPosition.sfen == record.initialPosition.sfen)
    #expect(moves(reread) == moves(record))
  }

  @Test func csaRoundTripKeepsMainLineAndTimesAndReportsDroppedContent() throws {
    let record = try record("variation-sjis.kif")
    #expect(record.csaDropsContent)
    let csa = CSAFormat.write(record)
    #expect(csa.contains("N+藤井"))
    let reread = try CSAFormat.parse(csa)
    #expect(moves(reread) == moves(record))
    #expect(
      reread.mainline.map { reread[$0].timeSpent } == record.mainline.map { record[$0].timeSpent })
    #expect(!reread.hasVariations)
    #expect(reread.metadataValue("先手") == "藤井")
  }

  @Test func sfenAndUSIPositionRoundTrip() throws {
    let sfen = "l6nl/5+P1gk/2np1S3/p1p4Pp/3P2Sp1/1PPb2P1P/P5GS1/R8/LN4bKL w RGgsn5p 1"
    #expect(try RecordText.parse(Data(sfen.utf8)).initialPosition.sfen == sfen)
    let command = "position sfen \(sfen) moves G*3a"
    let record = try GameRecord(usiPosition: command)
    #expect(record.usiPosition(at: record.mainline.last!) == command)
    let fromStart = "position startpos moves 7g7f 3c3d 8h2b+"
    let startRecord = try GameRecord(usiPosition: fromStart)
    #expect(startRecord.usiPosition(at: startRecord.mainline.last!) == fromStart)
    #expect(startRecord.usiPosition(at: GameRecord.rootID) == "position startpos")
  }

  @Test func brokenRecordsReportLineAndReason() throws {
    let noPawn = """
      手合割：平手
      手数----指手---------消費時間--
         1 ７六歩(77)
         2 ３四歩(33)
         3 ７五歩打
      """
    #expect(throws: RecordParseError(line: 5, reason: .illegalMove("７五歩打", .noPieceInHand))) {
      try KIFFormat.parse(noPawn)
    }
    let afterResign = """
      手数----指手---------消費時間--
         1 投了
         2 ３四歩(33)
      """
    #expect(throws: RecordParseError(line: 3, reason: .moveAfterSpecial)) {
      try KIFFormat.parse(afterResign)
    }
    let wrongNumber = """
      手数----指手---------消費時間--
         1 ７六歩(77)
         3 ３四歩(33)
      """
    #expect(
      throws: RecordParseError(line: 3, reason: .unexpectedMoveNumber(expected: 2, found: 3))
    ) {
      try KIFFormat.parse(wrongNumber)
    }
    let leavesKing = """
      V2.2
      P1 *  *  *  * -OU *  *  *  *
      P2 *  *  *  *  *  *  *  *  *
      P3 *  *  *  *  *  *  *  *  *
      P4 *  *  *  *  *  *  *  *  *
      P5 *  *  *  * -HI *  *  *  *
      P6 *  *  *  *  *  *  *  *  *
      P7 *  *  *  *  *  *  *  *  *
      P8 *  *  *  * +KI *  *  *  *
      P9 *  *  *  * +OU *  *  *  *
      +
      +5847KI
      """
    #expect(throws: RecordParseError(line: 12, reason: .illegalMove("+5847KI", .leavesKingInCheck)))
    {
      try CSAFormat.parse(leavesKing)
    }
  }

  @Test func nifuInRecordIsRejected() throws {
    let text = """
      手合割：平手
      手数----指手---------消費時間--
         1 ７六歩(77)
         2 ３四歩(33)
         3 ２六歩(27)
         4 ８四歩(83)
         5 ２五歩(26)
         6 ８五歩(84)
         7 ２四歩(25)
         8 同　歩(23)
         9 同　飛(28)
        10 ２三歩打
        11 ７五歩打
      """
    // Sente holds a pawn from ply 9 but already has one on file 7.
    #expect(throws: RecordParseError(line: 13, reason: .illegalMove("７五歩打", .nifu))) {
      try KIFFormat.parse(text)
    }
    var record = try GameRecord(usiPosition: "position sfen 4k4/9/9/9/9/9/4P4/9/4K4 b P 1")
    let before = record.nodes.count
    #expect(throws: RecordError.illegalMove(try Move(usi: "P*5e"), .nifu)) {
      try record.append(.move(Move(usi: "P*5e")), to: GameRecord.rootID)
    }
    #expect(record.nodes.count == before)
  }

  @Test func invalidCoordinatesAndTimesReportErrorsWithoutCrashing() throws {
    for move in ["７六歩(07)", "７六歩(77) (\(Int.max):20/00:00:00)"] {
      #expect(throws: RecordParseError(line: 2, reason: .invalidMoveText(move))) {
        try KIFFormat.parse("手数----指手---------消費時間--\n1 \(move)")
      }
    }
    #expect(throws: RecordParseError(line: 2, reason: .invalidBoard)) {
      try CSAFormat.parse("V2.2\nPI08HI\n-")
    }
    #expect(throws: RecordParseError(line: 5, reason: .invalidMoveText("Tnan"))) {
      try CSAFormat.parse("V3.0\nPI\n+\n+7776FU\nTnan")
    }
    #expect(throws: RecordParseError(line: 4, reason: .invalidMoveText("-7776FU"))) {
      try CSAFormat.parse("V2.2\nPI\n+\n-7776FU")
    }
  }

  @Test func csaRoundTripKeepsFractionalTimes() throws {
    let source = "'CSA encoding=UTF-8\nV3.0\nN+先手\nPI\n+\n+7776FU\nT15.123\n"
    let exported = try CSAFormat.write(RecordText.parse(Data(source.utf8)))
    #expect(exported == source)
  }
}
