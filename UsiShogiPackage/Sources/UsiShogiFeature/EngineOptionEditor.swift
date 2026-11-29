#if os(macOS)
  import SwiftUI
  import USIEngine

  @MainActor
  struct EngineOptionEditor: View {
    let option: USIOption
    @Bindable var model: EngineSettingsModel

    var body: some View {
      switch option.type {
      case .check:
        Toggle(option.name, isOn: $model[checkValue: option])
      case .spin:
        if let minimum = option.minimum, let maximum = option.maximum, minimum <= maximum {
          Stepper(
            "\(option.name): \(model[spinValue: option])",
            value: $model[spinValue: option],
            in: minimum...maximum
          )
        } else {
          TextField(option.name, value: $model[spinValue: option], format: .number)
        }
      case .combo:
        Picker(option.name, selection: $model[stringValue: option]) {
          ForEach(option.variables, id: \.self) { Text($0).tag($0) }
        }
      case .button:
        Button(option.name) { model.fireButton(option) }
      case .string, .filename:
        TextField(option.name, text: $model[stringValue: option])
      }
    }
  }
#endif
