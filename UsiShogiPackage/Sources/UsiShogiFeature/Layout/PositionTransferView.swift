import SwiftUI

struct PositionTransferView: View {
  @Bindable var model: ShogiSessionModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("局面の入出力").font(.headline)
      HStack {
        Button {
          model.copyCurrentSFEN()
        } label: {
          Text("SFENをコピー").frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("copy-sfen")
        Button {
          model.copyCurrentUSIPosition()
        } label: {
          Text("USI positionをコピー").frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("copy-usi-position")
      }
      TextField("SFEN または position …", text: $model.pastedPositionText, axis: .vertical)
        .lineLimit(1...3)
        .textFieldStyle(.roundedBorder)
        .frame(minHeight: 44)
        .accessibilityIdentifier("position-import-field")
      HStack {
        PasteButton(payloadType: String.self) { values in
          if let value = values.first { model.pastedPositionText = value }
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("貼り付け")
        .frame(minHeight: 44)
        .accessibilityIdentifier("paste-position")
        Button {
          model.importPositionText()
        } label: {
          Text("局面を読み込む").frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("import-position")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityIdentifier("position-transfer")
  }
}
