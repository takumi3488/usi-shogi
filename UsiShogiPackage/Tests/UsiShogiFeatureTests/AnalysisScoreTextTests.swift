import Testing
import USIEngine

@testable import UsiShogiFeature

@Test func centipawnTextCoversSignsZeroAndLargeValues() {
  #expect(AnalysisScoreText.text(for: .centipawns(100, bound: .none)) == "評価 +100 cp・先手有利")
  #expect(AnalysisScoreText.text(for: .centipawns(0, bound: .none)) == "評価 0 cp・互角")
  #expect(AnalysisScoreText.text(for: .centipawns(-100, bound: .none)) == "評価 -100 cp・後手有利")
  #expect(
    AnalysisScoreText.text(for: .centipawns(12345, bound: .none))
      == "評価 +12345 cp・先手有利")
  #expect(
    AnalysisScoreText.text(for: .centipawns(-12345, bound: .none))
      == "評価 -12345 cp・後手有利")
}

@Test func centipawnBoundsStayAfterTheNumberAndUncertainSidesAreOnlySenteBased() {
  #expect(
    AnalysisScoreText.text(for: .centipawns(12345, bound: .lower))
      == "評価 +12345 cp以上・先手有利")
  #expect(
    AnalysisScoreText.text(for: .centipawns(12345, bound: .upper))
      == "評価 +12345 cp以下・先手基準")
  #expect(
    AnalysisScoreText.text(for: .centipawns(-12345, bound: .lower))
      == "評価 -12345 cp以上・先手基準")
  #expect(
    AnalysisScoreText.text(for: .centipawns(-12345, bound: .upper))
      == "評価 -12345 cp以下・後手有利")
  #expect(AnalysisScoreText.text(for: .centipawns(0, bound: .lower)) == "評価 0 cp以上・先手基準")
}

@Test func mateTextNamesTheMatingSideWithoutInventingOneForZero() {
  #expect(AnalysisScoreText.text(for: .mate(5, bound: .none)) == "先手が5手で詰ます")
  #expect(AnalysisScoreText.text(for: .mate(-6, bound: .none)) == "後手が6手で詰ます")
  #expect(AnalysisScoreText.text(for: .mate(5, bound: .lower)) == "先手が5手以上で詰ます")
  #expect(AnalysisScoreText.text(for: .mate(5, bound: .upper)) == "詰み +5手以下・先手基準")

  let zero = AnalysisScoreText.text(for: .mate(0, bound: .none))
  #expect(zero == "詰み 0手")
  #expect(!zero.contains("先手が"))
  #expect(!zero.contains("後手が"))
  #expect(!AnalysisScoreText.text(for: .mate(Int.min, bound: .none)).isEmpty)

}

@Test func missingScoreIsNotZero() {
  #expect(AnalysisScoreText.text(for: nil) == "評価なし")
}
