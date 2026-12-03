import SwiftUI

struct RecordShelfView: View {
  @Bindable var model: ShogiSessionModel

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("棋譜棚").font(.headline)
      HStack(spacing: 8) {
        Button {
          model.createNewRecord()
        } label: {
          Text("新規").frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("new-record")
        Button {
          model.openBundledSample()
        } label: {
          Text("サンプル棋譜を開く").frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("open-sample-record")
      }
      Button {
        model.isImporterPresented = true
      } label: {
        Label("棋譜を開く…", systemImage: "folder")
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("open-record")

      List {
        ForEach(model.shelf) { entry in
          Button {
            model.openRecord(entry.id)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(entry.name).font(.body).lineLimit(2)
              if let error = entry.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(
                  horizontal: false, vertical: true)
              } else if entry.id == model.activeRecordID {
                Text("表示中").font(.caption).foregroundStyle(.secondary)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(entry.errorMessage.map { "\(entry.name)、エラー、\($0)" } ?? entry.name)
          .accessibilityIdentifier("shelf-record-\(entry.id.uuidString)")
        }
      }
      .listStyle(.plain)
      .accessibilityIdentifier("record-shelf-list")

      #if os(macOS)
        NavigationLink("エンジン設定…") { EngineSettingsView() }
          .accessibilityIdentifier("engine-settings")
      #endif
    }
    .padding(12)
    .frame(minWidth: 190, idealWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("record-shelf")
  }
}
