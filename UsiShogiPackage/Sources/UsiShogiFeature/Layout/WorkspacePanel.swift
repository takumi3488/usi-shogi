enum WorkspacePanel: String, CaseIterable, Identifiable {
  case steps
  case analysis
  case shelf

  var id: Self { self }

  var title: String {
    switch self {
    case .steps: "手順"
    case .analysis: "検討"
    case .shelf: "棋譜棚"
    }
  }
}
