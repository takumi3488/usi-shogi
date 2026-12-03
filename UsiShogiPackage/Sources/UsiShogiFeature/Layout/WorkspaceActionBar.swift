import SwiftUI

struct WorkspaceActionBar: View {
  @Bindable var model: ShogiSessionModel
  let compact: Bool
  let exportCSA: () -> Void
  var columns = 6

  private static let compactActions: [WorkspaceAction.Kind] = [
    .open, .save, .back, .forward, .flip,
  ]
  private static let moreActions: [WorkspaceAction.Kind] = [
    .sample, .annotate, .exportCSA, .settings,
  ]

  var body: some View {
    if compact {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 44), spacing: 4), count: columns),
        spacing: 0
      ) {
        ForEach(Self.compactActions, id: \.rawValue) { kind in
          WorkspaceAction(kind: kind, model: model, exportCSA: exportCSA, compact: true)
            .frame(maxWidth: .infinity)
        }
        Menu {
          ForEach(Self.moreActions, id: \.rawValue) { kind in
            WorkspaceAction(kind: kind, model: model, exportCSA: exportCSA)
          }
        } label: {
          Label("その他", systemImage: "ellipsis.circle")
            .labelStyle(.iconOnly)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("その他")
        .accessibilityIdentifier("action-more")
        .buttonStyle(.plain)
      }
      .accessibilityElement(children: .contain)
      .buttonStyle(.plain)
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
