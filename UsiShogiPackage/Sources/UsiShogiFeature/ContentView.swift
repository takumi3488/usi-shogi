import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
  import UIKit
#endif

@MainActor
public struct ContentView: View {
  @State private var model: ShogiSessionModel
  #if !os(macOS)
    @State private var presentedPanel: WorkspacePanel?
  #endif
  @State private var isExporting = false
  @State private var exportDocument = TextExportDocument(text: "")
  @State private var exportFilename = "棋譜.csa"

  public init(model: ShogiSessionModel = ShogiSessionModel()) {
    _model = State(initialValue: model)
  }

  public var body: some View {
    Group {
      #if os(macOS)
        NavigationSplitView {
          RecordShelfView(model: model)
        } content: {
          VStack(spacing: 8) {
            StatusBannerView(statusText: model.statusText, clear: model.clearStatus)
            WorkspaceActionBar(model: model, compact: false, exportCSA: beginCSAExport)
            BoardWorkspaceControls(model: model)
            BoardView(model: model)
          }
          .padding(12)
          .navigationTitle("将棋")
          .accessibilityElement(children: .contain)
          .accessibilityIdentifier("board-column")
        } detail: {
          RecordInspectorView(model: model, exportCSA: beginCSAExport)
            .navigationTitle("棋譜と検討")
        }
        .navigationSplitViewStyle(.balanced)
      #else
        if #available(iOS 26, *), UIDevice.current.userInterfaceIdiom == .pad {
          NavigationStack {
            mobileWorkspace
              .navigationTitle("将棋")
              .navigationBarTitleDisplayMode(.inline)
          }
        } else {
          mobileWorkspace
        }
      #endif
    }
    .fileImporter(
      isPresented: $model.isImporterPresented,
      allowedContentTypes: [.item],
      allowsMultipleSelection: true
    ) { result in
      switch result {
      case .success(let urls): model.openURLs(urls)
      case .failure(let error): model.statusText = "棋譜を開けません: \(error.localizedDescription)"
      }
    }
    .fileExporter(
      isPresented: $isExporting,
      document: exportDocument,
      contentType: .plainText,
      defaultFilename: exportFilename
    ) { result in
      switch result {
      case .success(let url): model.statusText = "\(url.lastPathComponent) に出力しました"
      case .failure(let error): model.statusText = "ファイルを出力できません: \(error.localizedDescription)"
      }
    }
    .onOpenURL { model.openURL($0) }
    .onChange(of: model.liveGameNode) { _, _ in model.syncLiveRecord() }
    .task(id: model.analysisTarget) {
      if let target = model.analysisTarget { await model.analyze(target) }
    }
    .dropDestination(for: URL.self) { urls, _ in
      model.openURLs(urls)
      return !urls.isEmpty
    }
    #if os(macOS)
      .focusedSceneValue(\.shogiSessionModel, model)
    #endif
  }

  #if !os(macOS)
    private var mobileWorkspace: some View {
      GeometryReader { geometry in
        let layoutHeight = geometry.size.height + geometry.safeAreaInsets.bottom
        if geometry.size.width >= 950 && geometry.size.width > layoutHeight && layoutHeight >= 550 {
          WideWorkspaceView(
            model: model, presentedPanel: $presentedPanel, exportCSA: beginCSAExport)
        } else {
          CompactWorkspaceView(
            model: model, presentedPanel: $presentedPanel, availableSize: geometry.size,
            exportCSA: beginCSAExport)
        }
      }
      .sheet(item: $presentedPanel) { panel in
        WorkspacePanelView(panel: panel, model: model)
      }
      .sheet(isPresented: $model.isSettingsPresented) {
        NavigationStack {
          AppSettingsView()
            .navigationTitle("設定")
            .toolbar {
              ToolbarItem(placement: .confirmationAction) {
                Button("閉じる") { model.isSettingsPresented = false }
                  .accessibilityIdentifier("close-settings")
              }
            }
        }
      }
    }
  #endif

  private var exportBaseName: String {
    let name = model.activeRecordName
    guard let separator = name.lastIndex(of: ".") else { return name }
    return String(name[..<separator])
  }

  private func beginCSAExport() {
    exportFilename = "\(exportBaseName).csa"
    exportDocument = TextExportDocument(text: model.exportCSA())
    isExporting = true
  }
}
