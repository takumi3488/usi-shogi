import USIEngine

/// Display text for one analysis score. Input scores are already normalized to sente's perspective.
enum AnalysisScoreText {
  static func text(for score: USIScore?) -> String {
    guard let score else { return "評価なし" }
    switch score {
    case .centipawns(let value, let bound):
      return "評価 \(signed(value)) cp\(boundSuffix(bound))・\(cpAdvantage(value, bound: bound))"
    case .mate(let value, let bound):
      return mateText(value, bound: bound)
    }
  }

  private static func cpAdvantage(_ value: Int, bound: USIScoreBound) -> String {
    if value == 0 { return bound == .none ? "互角" : "先手基準" }
    if value > 0 { return bound == .upper ? "先手基準" : "先手有利" }
    return bound == .lower ? "先手基準" : "後手有利"
  }

  private static func mateText(_ value: Int, bound: USIScoreBound) -> String {
    let suffix = boundSuffix(bound)
    if value == 0 {
      return bound == .none ? "詰み 0手" : "詰み 0手\(suffix)・先手基準"
    }
    let directionIsCertain = value > 0 ? bound != .upper : bound != .lower
    guard directionIsCertain else {
      return "詰み \(signed(value))手\(suffix)・先手基準"
    }
    let side = value > 0 ? "先手" : "後手"
    return "\(side)が\(value.magnitude)手\(suffix)で詰ます"
  }

  private static func signed(_ value: Int) -> String {
    value > 0 ? "+\(value)" : "\(value)"
  }

  private static func boundSuffix(_ bound: USIScoreBound) -> String {
    switch bound {
    case .none: ""
    case .lower: "以上"
    case .upper: "以下"
    }
  }
}
