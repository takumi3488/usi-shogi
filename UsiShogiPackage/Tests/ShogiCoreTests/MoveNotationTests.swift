import Foundation
import Testing

@testable import ShogiCore

struct MoveNotationTests {
  private func position(_ sfen: String) throws -> Position {
    try Position(sfen: sfen)
  }

  private func apply(_ position: Position, _ usi: [String]) -> Position {
    usi.reduce(position) { current, text in
      guard let move = try? Move(usi: text), let next = try? current.applying(move) else {
        preconditionFailure("test move \(text) is not legal in the fixture position")
      }
      return next
    }
  }

  private func text(_ usi: String, in position: Position, previousTo: Square? = nil) throws
    -> String
  {
    MoveNotation.displayText(try Move(usi: usi), in: position, previousTo: previousTo)
  }

  // MARK: - Basic moves

  @Test func sentePawnMove() throws {
    #expect(try text("7g7f", in: .startpos) == "▲７六歩")
  }

  @Test func gotePawnMove() throws {
    let position = apply(.startpos, ["7g7f"])
    #expect(try text("3c3d", in: position) == "△３四歩")
  }

  @Test func promotion() throws {
    let position = apply(.startpos, ["7g7f", "3c3d"])
    #expect(try text("8h2b+", in: position) == "▲２二角成")
  }

  @Test func nonPromotionWhenOptional() throws {
    // 2八の飛車を2三へ進める手は成・不成を選べる。不成を選んだ場合に「不成」がつく。
    let position = try position("4k4/9/9/9/9/9/9/7R1/4K4 b - 1")
    #expect(try text("2h2c", in: position) == "▲２三飛不成")
    #expect(try text("2h2c+", in: position) == "▲２三飛成")
  }

  @Test func noNarazuOutsideZone() throws {
    // 成りゾーンの外から外への移動では「不成」はつかない。
    let position = try position("4k4/9/9/9/9/9/9/7R1/4K4 b - 1")
    #expect(try text("2h2g", in: position) == "▲２七飛")
  }

  @Test func drop() throws {
    let position = try position("4k4/9/9/9/9/9/9/9/4K4 b B 1")
    #expect(try text("B*5e", in: position) == "▲５五角打")
  }

  @Test func sameSquareAsPreviousMove() throws {
    // ▲2二角成 に△3一の銀で取り返す手は「同」になる。
    let position = apply(.startpos, ["7g7f", "3c3d", "8h2b+"])
    #expect(try text("3a2b", in: position, previousTo: Square(file: 2, rank: 2)) == "△同　銀")
  }

  @Test func noSameWhenDifferentSquare() throws {
    let position = apply(.startpos, ["7g7f", "3c3d", "8h2b+"])
    #expect(try text("4a4b", in: position, previousTo: Square(file: 2, rank: 2)) == "△４二金")
  }

  // MARK: - Disambiguation: gold-like pieces

  @Test func goldsWithDistinctActions() throws {
    // 日本将棋連盟の記入例: 9三の金が8二へ「金上」、7二の金が8二へ「金寄」。
    let position = try position("4k4/2G6/G8/9/9/9/9/9/4K4 b - 1")
    #expect(try text("9c8b", in: position) == "▲８二金上")
    #expect(try text("7b8b", in: position) == "▲８二金寄")
  }

  @Test func goldsWithAdvanceAndRetreat() throws {
    // 記入例: 4三の金が3二へ「金上」、3一の金が3二へ「金引」。
    let position = try position("4k1G2/9/5G3/9/9/9/9/9/4K4 b - 1")
    #expect(try text("4c3b", in: position) == "▲３二金上")
    #expect(try text("3a3b", in: position) == "▲３二金引")
  }

  @Test func goldsSideBySideUseLeftRight() throws {
    // 同じ動作のときは右・左で区別する: 9二→8一「金左」、7二→8一「金右」。
    let position = try position("4k4/G1G6/9/9/9/9/9/9/4K4 b - 1")
    #expect(try text("9b8a", in: position) == "▲８一金左")
    #expect(try text("7b8a", in: position) == "▲８一金右")
  }

  @Test func straightAdvanceUsesChoku() throws {
    // 横に並んだ金が1段上がるとき、まっすぐの方は「直」: 8九→7八「金左」、7九→7八「金直」。
    let position = try position("4k4/9/9/9/9/9/9/9/1GG1K4 b - 1")
    #expect(try text("8i7h", in: position) == "▲７八金左")
    #expect(try text("7i7h", in: position) == "▲７八金直")
  }

  @Test func threeOrMoreTokinsComposite() throws {
    // 記入例(と金): 7九→8八「右」、8九→8八「直」、9九→8八「左上」、9八→8八「寄」、8七→8八「引」。
    let board = try position("4k4/9/9/9/9/9/1+P7/+P8/+P+P+P1K4 b - 1")
    #expect(try text("7i8h", in: board) == "▲８八と右")
    #expect(try text("8i8h", in: board) == "▲８八と直")
    #expect(try text("9i8h", in: board) == "▲８八と左上")
    #expect(try text("9h8h", in: board) == "▲８八と寄")
    #expect(try text("8g8h", in: board) == "▲８八と引")
  }

  // MARK: - Disambiguation: knights

  @Test func knightsUseLeftRight() throws {
    // 8九の桂が7七へ「桂左」、6九の桂が7七へ「桂右」。
    let position = try position("4k4/9/9/9/9/9/9/9/1N1NK4 b - 1")
    #expect(try text("8i7g", in: position) == "▲７七桂左")
    #expect(try text("6i7g", in: position) == "▲７七桂右")
  }

  // MARK: - Disambiguation: long-range pieces

  @Test func dragonsWithDistinctActions() throws {
    // 9一の竜が8二へ「竜引」、8四の竜が8二へ「竜上」。
    let position = try position("+R3k4/9/9/1+R7/9/9/9/9/4K4 b - 1")
    #expect(try text("9a8b", in: position) == "▲８二龍引")
    #expect(try text("8d8b", in: position) == "▲８二龍上")
  }

  @Test func dragonsWithSameActionUseLeftRight() throws {
    // 5五の竜が3五へ「竜左」、1五の竜が3五へ「竜右」(「直」は使わない)。
    let position = try position("4k4/9/9/9/4+R3+R/9/9/9/4K4 b - 1")
    #expect(try text("5e3e", in: position) == "▲３五龍左")
    #expect(try text("1e3e", in: position) == "▲３五龍右")
  }

  @Test func horsesUseLeftRightNotChoku() throws {
    // 9九の馬が8八へ「馬左」、8九の馬が8八へ「馬右」。まっすぐでも「直」は使わない。
    let position = try position("4k4/9/9/9/9/9/9/9/+B+B2K4 b - 1")
    #expect(try text("9i8h", in: position) == "▲８八馬左")
    #expect(try text("8i8h", in: position) == "▲８八馬右")
  }

  // MARK: - Gote perspective

  @Test func goteLeftRightIsMirrored() throws {
    // 後手では右・左が逆になる: 4一の桂が3三へ「桂右」、2一の桂が3三へ「桂左」。
    let position = try position("4kn1n1/9/9/9/9/9/9/9/4K4 w - 1")
    #expect(try text("4a3c", in: position) == "△３三桂右")
    #expect(try text("2a3c", in: position) == "△３三桂左")
  }

  @Test func goteAdvanceIsMirrored() throws {
    // 後手は段が増える方向が「上」: 4五の金が4六へは「上」、3六の金が4六へは「寄」。
    let position = try position("4k4/9/9/9/5g3/6g2/9/9/4K4 w - 1")
    #expect(try text("4e4f", in: position) == "△４六金上")
    #expect(try text("3f4f", in: position) == "△４六金寄")
  }

  // MARK: - Lines

  @Test func displayLineStepsThePosition() throws {
    let line = MoveNotation.displayLine(
      pv: ["7g7f", "3c3d", "8h2b+", "3a2b"], from: .startpos, previousTo: nil)
    #expect(line == ["▲７六歩", "△３四歩", "▲２二角成", "△同　銀"])
  }

  @Test func displayLineFirstMoveUsesPreviousTo() throws {
    // 解析中の局面に至った直前の手と同じ地点への着手は、読み筋の途中でも「同」になる。
    let capture = apply(.startpos, ["7g7f", "3c3d", "8h2b+"])
    let reply = MoveNotation.displayLine(
      pv: ["3a2b"], from: capture, previousTo: Square(file: 2, rank: 2))
    #expect(reply == ["△同　銀"])
  }

  @Test func displayLineStopsAtIllegalMove() throws {
    let line = MoveNotation.displayLine(pv: ["7g7f", "9a9i"], from: .startpos, previousTo: nil)
    #expect(line == ["▲７六歩"])
  }
  // MARK: - Review additions

  @Test func forcedPromotionKnightShowsNariAndNeverNarazu() throws {
    // 桂馬が1段目に入るときは成りが強制され、「不成」は出ない。
    let position = try position("4k4/9/7N1/9/9/9/9/9/4K4 w - 1")
    #expect(try text("2c1a+", in: position) == "▲１一桂成")
    #expect(try text("2c1a", in: position) == "▲１一桂")
  }

  @Test func goldAndTokinAreDistinctKinds() throws {
    // 金と「と」は別の駒種なので、同じ地点へ行けても区別記号は付かない。
    let position = try position("4k4/9/9/9/4+PG3/9/9/9/4K4 w - 1")
    #expect(try text("4e4d", in: position) == "▲４四金")
    #expect(try text("5e4d", in: position) == "▲４四と")
  }

  @Test func dragonsRetreatDistinctActions() throws {
    // 同じ筋の竜2枚: 前へ進む方は「上」、後ろへ引く方は「引」だけで区別できる。
    let position = try position("k3+R4/9/9/9/9/9/9/9/4+R3K w - 1")
    #expect(try text("5a5e", in: position) == "▲５五龍引")
    #expect(try text("5i5e", in: position) == "▲５五龍上")
  }

  @Test func dragonsSameActionUsesRightLeft() throws {
    // 2枚の竜がともに斜め後ろに引く場合は右・左で区別する。
    let position = try position("4k4/9/9/9/9/4+R1+R2/9/9/4K4 w - 1")
    #expect(try text("3f4g", in: position) == "▲４七龍右")
    #expect(try text("5f4g", in: position) == "▲４七龍左")
  }

  @Test func pinnedPieceStillDisambiguates() throws {
    // 5筋の金は飛車にピンされて動けないが、棋譜の慣例では区別判定には数える。
    // よって自由な4八の金の直進には「直」が付く。
    let position = try position("k3r4/9/9/9/9/9/9/4GG3/4K4 b - 1")
    #expect(try text("4h4g", in: position) == "▲４七金直")
  }

}
