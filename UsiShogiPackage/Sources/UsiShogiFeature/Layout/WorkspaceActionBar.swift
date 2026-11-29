import SwiftUI

struct WorkspaceActionBar: View {
  @Bindable var model: ShogiSessionModel
  let compact: Bool
  let exportCSA: () -> Void

  private static let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

  var body: some View {
    if compact {
      LazyVGrid(columns: Self.columns, spacing: 6) {
        ForEach(WorkspaceAction.Kind.allCases, id: \.rawValue) { kind in
          WorkspaceAction(kind: kind, model: model, exportCSA: exportCSA)
        }
      }
    } else {
      HStack(spacing: 6) {
        ForEach(WorkspaceAction.Kind.allCases, id: \.rawValue) { kind in
          WorkspaceAction(kind: kind, model: model, exportCSA: exportCSA)
        }
        Spacer(minLength: 0)
      }
      .buttonStyle(.bordered)
    }
  }
}
