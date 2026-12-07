import USIEngine

/// Compact display and VoiceOver text for one analysis score. Input scores are already normalized to sente's perspective.
enum AnalysisScoreText {
  static func compact(for score: USIScore?) -> String {
    guard let score else { return "—" }
    switch score {
    case .centipawns(let value, let bound):
      return "\(boundPrefix(bound))\(signed(value))"
    case .mate(let value, let bound):
      return "詰\(boundPrefix(bound))\(signed(value))"
    }
  }

  static func label(move: String, score: USIScore?) -> String {
    "\(move) \(compact(for: score))、\(spokenText(for: score))"
  }

  static func spokenText(for score: USIScore?) -> String {
    guard let score else { return "評価なし" }
    switch score {
    case .centipawns(let value, let bound):
      return centipawnSpokenText(value, bound: bound)
    case .mate(let value, let bound):
      return mateSpokenText(value, bound: bound)
    }
  }

  private static func centipawnSpokenText(_ value: Int, bound: USIScoreBound) -> String {
    let amount = value == 0 ? "0" : "\(signWord(value))\(value.magnitude)"
    let scoreText = "先手基準の評価、\(amount)cp\(boundSuffix(bound))"
    if value == 0 { return scoreText + (bound == .none ? "で互角" : "。実際の有利側は未確定") }
    if value > 0 { return scoreText + (bound == .upper ? "。実際の有利側は未確定" : "で先手有利") }
    return scoreText + (bound == .lower ? "。実際の有利側は未確定" : "で後手有利")
  }

  private static func mateSpokenText(_ value: Int, bound: USIScoreBound) -> String {
    let suffix = boundSuffix(bound)
    if value == 0 {
      return "詰み0手\(suffix)。詰ます側は推定しない"
    }
    let directionIsCertain = value > 0 ? bound != .upper : bound != .lower
    if !directionIsCertain {
      return "詰み\(signWord(value))\(value.magnitude)手\(suffix)、先手基準。詰ます側は未確定"
    }
    let side = value > 0 ? "先手" : "後手"
    return "\(side)が\(value.magnitude)手\(suffix)で詰ます"
  }

  private static func signWord(_ value: Int) -> String {
    value > 0 ? "プラス" : "マイナス"
  }

  private static func signed(_ value: Int) -> String {
    value > 0 ? "+\(value)" : "\(value)"
  }

  private static func boundPrefix(_ bound: USIScoreBound) -> String {
    switch bound {
    case .none: ""
    case .lower: "≥"
    case .upper: "≤"
    }
  }

  private static func boundSuffix(_ bound: USIScoreBound) -> String {
    switch bound {
    case .none: ""
    case .lower: "以上"
    case .upper: "以下"
    }
  }
}
