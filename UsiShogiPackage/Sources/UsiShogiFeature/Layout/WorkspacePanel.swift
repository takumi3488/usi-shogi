enum WorkspacePanel: String, CaseIterable, Identifiable {
  case steps
  case analysis
  case game
  case shelf

  var id: Self { self }

  var title: String {
    switch self {
    case .steps: "手順"
    case .analysis: "検討"
    case .game: "対局"
    case .shelf: "棋譜棚"
    }
  }
}
