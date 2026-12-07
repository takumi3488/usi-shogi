import Testing
import USIEngine

@testable import UsiShogiFeature

@Test func compactCentipawnTextKeepsSignZeroAndLargeValues() {
  #expect(AnalysisScoreText.compact(for: .centipawns(100, bound: .none)) == "+100")
  #expect(AnalysisScoreText.compact(for: .centipawns(0, bound: .none)) == "0")
  #expect(AnalysisScoreText.compact(for: .centipawns(-100, bound: .none)) == "-100")
  #expect(AnalysisScoreText.compact(for: .centipawns(12345, bound: .none)) == "+12345")
  #expect(AnalysisScoreText.compact(for: .centipawns(-12345, bound: .none)) == "-12345")
}

@Test func compactBoundsUseShortPrefixes() {
  #expect(AnalysisScoreText.compact(for: .centipawns(100, bound: .lower)) == "≥+100")
  #expect(AnalysisScoreText.compact(for: .centipawns(-100, bound: .upper)) == "≤-100")
  #expect(AnalysisScoreText.compact(for: .centipawns(12345, bound: .upper)) == "≤+12345")
  #expect(AnalysisScoreText.compact(for: .centipawns(-12345, bound: .lower)) == "≥-12345")
}

@Test func compactMateAndMissingDoNotLookLikeCentipawns() {
  #expect(AnalysisScoreText.compact(for: .mate(5, bound: .none)) == "詰+5")
  #expect(AnalysisScoreText.compact(for: .mate(-6, bound: .none)) == "詰-6")
  #expect(AnalysisScoreText.compact(for: .mate(0, bound: .none)) == "詰0")
  #expect(AnalysisScoreText.compact(for: .mate(5, bound: .upper)) == "詰≤+5")
  #expect(AnalysisScoreText.compact(for: nil) == "—")
  #expect(!AnalysisScoreText.compact(for: .mate(Int.min, bound: .none)).isEmpty)
}

@Test func spokenCentipawnTextNamesBasisSideAndOnlyCertainAdvantage() {
  #expect(
    AnalysisScoreText.spokenText(for: .centipawns(100, bound: .none))
      == "先手基準の評価、プラス100cpで先手有利")
  #expect(
    AnalysisScoreText.spokenText(for: .centipawns(-100, bound: .none))
      == "先手基準の評価、マイナス100cpで後手有利")
  #expect(AnalysisScoreText.spokenText(for: .centipawns(0, bound: .none)) == "先手基準の評価、0cpで互角")
  #expect(
    AnalysisScoreText.spokenText(for: .centipawns(100, bound: .lower))
      == "先手基準の評価、プラス100cp以上で先手有利")
  #expect(
    AnalysisScoreText.spokenText(for: .centipawns(-100, bound: .upper))
      == "先手基準の評価、マイナス100cp以下で後手有利")
  #expect(
    AnalysisScoreText.spokenText(for: .centipawns(100, bound: .upper))
      == "先手基準の評価、プラス100cp以下。実際の有利側は未確定")
  #expect(
    AnalysisScoreText.spokenText(for: .centipawns(-100, bound: .lower))
      == "先手基準の評価、マイナス100cp以上。実際の有利側は未確定")
}

@Test func spokenMateAndMissingTextNameTheMeaning() {
  #expect(AnalysisScoreText.spokenText(for: .mate(5, bound: .none)) == "先手が5手で詰ます")
  #expect(AnalysisScoreText.spokenText(for: .mate(-6, bound: .none)) == "後手が6手で詰ます")
  #expect(AnalysisScoreText.spokenText(for: .mate(0, bound: .none)) == "詰み0手。詰ます側は推定しない")
  #expect(
    AnalysisScoreText.spokenText(for: .mate(5, bound: .upper))
      == "詰みプラス5手以下、先手基準。詰ます側は未確定")
  #expect(AnalysisScoreText.spokenText(for: nil) == "評価なし")
  #expect(
    AnalysisScoreText.label(move: "▲９六歩", score: .centipawns(100, bound: .none))
      == "▲９六歩 +100、先手基準の評価、プラス100cpで先手有利")
}
