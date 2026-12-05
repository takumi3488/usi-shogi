// SPDX-License-Identifier: MIT-0
// Copyright 2026 Abacus.AI, Inc. MIT No Attribution: you may use, copy, modify
// and distribute this file without restriction or attribution. Provided "as is",
// without warranty of any kind.

#if DEBUG && os(iOS)
  import Foundation
  import SwiftUI
  import UsiShogiFeature

  @MainActor
  func simlessFixtures(_ registry: SimlessRegistry) {
    registry.add("Start") {
      ContentView(model: fixtureModel("start", arguments: []))
    }
    registry.add("MidgameHands") {
      ContentView(model: fixtureModel("midgame", arguments: ["--simless-midgame"]))
    }
    registry.add("PromotionChoice") {
      ContentView(model: fixtureModel("promotion", arguments: ["--simless-promotion"]))
    }
    registry.add("IllegalMove") {
      ContentView(model: fixtureModel("illegal", arguments: ["--simless-illegal"]))
    }
    registry.add("RecordVariations") {
      ContentView(model: fixtureModel("variations", arguments: ["--simless-variations"]))
    }
    registry.add("BrokenRecordAndOpenRecord") {
      ContentView(model: fixtureModel("error-shelf", arguments: ["--simless-error-shelf"]))
    }
    registry.add("Annotation") {
      ContentView(model: fixtureModel("annotation", arguments: ["--simless-annotation"]))
    }
    registry.add("Analysis") {
      ContentView(model: fixtureModel("analysis", arguments: ["--simless-analysis"]))
    }
    registry.add("LiveGame") {
      ContentView(model: fixtureModel("live-game", arguments: ["--simless-live-game"]))
    }
    registry.add("AnalysisPanel") {
      NavigationStack {
        CandidatePanelView(model: fixtureModel("analysis-panel", arguments: ["--simless-analysis"]))
      }
    }
  }

  @MainActor
  private func fixtureModel(_ name: String, arguments: [String]) -> ShogiSessionModel {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "usi-shogi-simless-\(name)-\(UUID().uuidString)", isDirectory: true)
    return ShogiSessionModel(recordsDirectory: directory, launchArguments: arguments)
  }
#endif
