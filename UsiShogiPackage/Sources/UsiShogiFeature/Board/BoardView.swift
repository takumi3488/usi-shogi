import ShogiCore
import SwiftUI

struct BoardView: View {
  @Bindable var model: ShogiSessionModel
  var handsBesideBoard = false
  var boardSide: CGFloat?
  @FocusState private var boardFocused: Bool
  @State private var dragStart: Square?

  private static let columns = Array(
    repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 9)

  var body: some View {
    let layout =
      handsBesideBoard
      ? AnyLayout(HStackLayout(spacing: 6))
      : AnyLayout(VStackLayout(spacing: 6))
    layout {
      handView(for: .gote)
      GeometryReader { geometry in
        let side = min(geometry.size.width, geometry.size.height)
        let position = model.currentPosition
        let destinations = model.selectedDestinations
        let lastMoves = model.lastMoveSquares
        let checkedKing = checkedKingSquare(in: position)
        ZStack(alignment: .topLeading) {
          LazyVGrid(columns: Self.columns, spacing: 0) {
            ForEach(displayedSquares, id: \.self) { square in
              squareButton(
                square, side: side / 9, position: position, destinations: destinations,
                lastMoves: lastMoves, checkedKing: checkedKing)
            }
          }
          .frame(width: side, height: side)

          annotationLayer(size: side)
            .frame(width: side, height: side)
            .allowsHitTesting(model.annotationMode)
            .gesture(annotationGesture(side: side))
        }
        .frame(width: side, height: side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
        .focused($boardFocused)
        .accessibilityIdentifier("shogi-board")
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return, .escape]) {
          press in
          switch press.key {
          case .leftArrow: model.moveCursor(fileBy: model.isFlipped ? -1 : 1, rankBy: 0)
          case .rightArrow: model.moveCursor(fileBy: model.isFlipped ? 1 : -1, rankBy: 0)
          case .upArrow: model.moveCursor(fileBy: 0, rankBy: model.isFlipped ? 1 : -1)
          case .downArrow: model.moveCursor(fileBy: 0, rankBy: model.isFlipped ? -1 : 1)
          case .return: model.activateCursor()
          case .escape: model.cancelSelection()
          default: return .ignored
          }
          return .handled
        }
      }
      .aspectRatio(1, contentMode: .fit)
      .frame(height: boardSide)

      handView(for: .sente)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .contain)
  }

  private var displayedSquares: [Square] {
    var squares = (1...9).flatMap { rank in
      (1...9).reversed().map { file in Square(file: file, rank: rank) }
    }
    if model.isFlipped { squares.reverse() }
    return squares
  }

  private func squareButton(
    _ square: Square, side: CGFloat, position: Position, destinations: [Square],
    lastMoves: Set<Square>, checkedKing: Square?
  ) -> some View {
    let piece = position.piece(at: square)
    let isSelected: Bool
    if case .square(let selected) = model.selection {
      isSelected = selected == square
    } else {
      isSelected = false
    }
    let isDestination = destinations.contains(square)
    let isLastMove = lastMoves.contains(square)
    let isCursor = model.cursorSquare == square
    let isCheckedKing = checkedKing == square

    return Button {
      boardFocused = true
      model.selectSquare(square)
    } label: {
      ZStack {
        Rectangle().fill(squareColor(square))
        if isDestination {
          Circle().fill(SwiftUI.Color.black.opacity(0.32)).frame(
            width: side * 0.24, height: side * 0.24
          )
          .accessibilityHidden(true)
        }
        if let piece {
          Text(pieceSymbol(piece.kind))
            .font(.system(size: side * 0.52, weight: .medium, design: .serif))
            .foregroundStyle(
              piece.color == .sente ? SwiftUI.Color.black : SwiftUI.Color.black.opacity(0.78)
            )
            .rotationEffect(piece.color == .gote ? .degrees(180) : .zero)
            .accessibilityHidden(true)
        }
        if isCheckedKing {
          Circle().stroke(SwiftUI.Color.red, lineWidth: max(2, side * 0.06))
            .padding(side * 0.08)
            .overlay(alignment: .topTrailing) {
              Text("王手").font(.system(size: max(8, side * 0.17), weight: .bold))
                .padding(2).background(.red, in: Capsule()).foregroundStyle(.white)
            }
            .accessibilityHidden(true)
        }
        if isLastMove {
          RoundedRectangle(cornerRadius: 3).stroke(
            SwiftUI.Color.orange, style: StrokeStyle(lineWidth: max(2, side * 0.045), dash: [4, 2])
          )
          .padding(2).accessibilityHidden(true)
        }
        if isSelected {
          RoundedRectangle(cornerRadius: 2).stroke(
            SwiftUI.Color.purple, lineWidth: max(3, side * 0.07)
          )
          .padding(1).accessibilityHidden(true)
        }
        if isCursor {
          RoundedRectangle(cornerRadius: 1).stroke(
            SwiftUI.Color.blue, lineWidth: max(1, side * 0.025)
          )
          .padding(4).accessibilityHidden(true)
        }
      }
      .frame(width: side, height: side)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      squareAccessibilityLabel(
        square, piece: piece, selected: isSelected, destination: isDestination,
        lastMove: isLastMove, checkedKing: isCheckedKing, cursor: isCursor)
    )
    .accessibilityIdentifier("board-square-\(square.usi)")
  }

  private func checkedKingSquare(in position: Position) -> Square? {
    guard position.isInCheck else { return nil }
    for rank in 1...9 {
      for file in 1...9 {
        let square = Square(file: file, rank: rank)
        if let piece = position.piece(at: square), piece.kind == .king,
          piece.color == position.sideToMove
        {
          return square
        }
      }
    }
    return nil
  }

  private func handView(for color: ShogiCore.Color) -> some View {
    let hand = model.currentPosition.hand(for: color)
    let heldKinds = PieceKind.handKinds.filter { hand.count(of: $0) > 0 }
    let layout =
      handsBesideBoard
      ? AnyLayout(VStackLayout(spacing: 2))
      : AnyLayout(HStackLayout(spacing: 4))
    return layout {
      Text(
        handsBesideBoard
          ? (color == .gote ? "後手" : "先手")
          : (color == .gote ? "後手の持駒" : "先手の持駒")
      )
      .font(.caption).foregroundStyle(.secondary)
      .fixedSize()
      ScrollView(handsBesideBoard ? .vertical : .horizontal) {
        layout {
          if heldKinds.isEmpty {
            Text("なし")
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .frame(minWidth: 44, minHeight: 44)
              .accessibilityIdentifier("empty-hand-\(color.rawValue)")
          } else {
            ForEach(heldKinds, id: \.self) { kind in
              let count = hand.count(of: kind)
              let selected = isSelectedHandPiece(kind)
              Button {
                if color == model.currentPosition.sideToMove || model.isGameInputBlocked {
                  model.selectHandPiece(kind)
                }
              } label: {
                Text(pieceSymbol(kind))
                  .font(.system(size: 20, weight: .medium, design: .serif))
                  .rotationEffect(color == .gote ? .degrees(180) : .zero)
                  .frame(width: 44, height: 44)
                  .overlay(alignment: .topTrailing) {
                    Text("×\(count)")
                      .font(.caption2.monospacedDigit())
                      .fixedSize(horizontal: true, vertical: false)
                      .padding(.horizontal, 3)
                      .background(.background, in: Capsule())
                  }
                  .background(
                    selected ? SwiftUI.Color.purple.opacity(0.2) : SwiftUI.Color.clear,
                    in: RoundedRectangle(cornerRadius: 5)
                  )
                  .overlay(
                    RoundedRectangle(cornerRadius: 5).stroke(
                      selected ? SwiftUI.Color.purple : SwiftUI.Color.secondary.opacity(0.25),
                      lineWidth: selected ? 2 : 1))
              }
              .buttonStyle(.plain)
              .disabled(color != model.currentPosition.sideToMove && !model.isGameInputBlocked)
              .accessibilityLabel(
                "\(color == .sente ? "先手" : "後手")の持駒、\(pieceName(kind))、\(count)枚\(selected ? "、選択中" : "")"
              )
              .accessibilityIdentifier("hand-\(color.rawValue)-\(kind.rawValue)")
            }
          }
        }
      }
      .frame(width: handsBesideBoard ? 46 : nil, height: handsBesideBoard ? nil : 44)
    }
    .accessibilityElement(children: .contain)
  }

  private func isSelectedHandPiece(_ kind: PieceKind) -> Bool {
    guard case .hand(let selectedKind) = model.selection else { return false }
    return selectedKind == kind
  }

  private func annotationLayer(size: CGFloat) -> some View {
    Canvas { context, _ in
      for annotation in model.currentAnnotations {
        guard let from = Square(usi: annotation.from) else { continue }
        let start = center(of: from, size: size)
        if annotation.kind == .square {
          let rect = CGRect(
            x: start.x - size / 22, y: start.y - size / 22, width: size / 11, height: size / 11)
          context.stroke(
            Path(roundedRect: rect, cornerRadius: 4), with: .color(.orange), lineWidth: 3)
        } else if let targetText = annotation.to, let target = Square(usi: targetText) {
          let end = center(of: target, size: size)
          var path = Path()
          path.move(to: start)
          path.addLine(to: end)
          context.stroke(
            path, with: .color(.orange), style: StrokeStyle(lineWidth: 4, lineCap: .round))
          let angle = atan2(end.y - start.y, end.x - start.x)
          var head = Path()
          head.move(to: end)
          head.addLine(
            to: CGPoint(x: end.x - 12 * cos(angle - .pi / 6), y: end.y - 12 * sin(angle - .pi / 6)))
          head.move(to: end)
          head.addLine(
            to: CGPoint(x: end.x - 12 * cos(angle + .pi / 6), y: end.y - 12 * sin(angle + .pi / 6)))
          context.stroke(
            head, with: .color(.orange), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
      }
    }
  }

  private func annotationGesture(side: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 8)
      .onChanged { value in
        if dragStart == nil { dragStart = square(at: value.startLocation, side: side) }
      }
      .onEnded { value in
        defer { dragStart = nil }
        guard model.annotationMode,
          let from = dragStart ?? square(at: value.startLocation, side: side)
        else { return }
        let to = square(at: value.location, side: side) ?? from
        if from == to || hypot(value.translation.width, value.translation.height) < 12 {
          model.selectSquare(from)
        } else {
          model.drawArrow(from: from, to: to)
        }
      }
  }

  private func square(at point: CGPoint, side: CGFloat) -> Square? {
    let fileColumn = min(8, max(0, Int(point.x / (side / 9))))
    let rankRow = min(8, max(0, Int(point.y / (side / 9))))
    let file = model.isFlipped ? fileColumn + 1 : 9 - fileColumn
    let rank = model.isFlipped ? 9 - rankRow : rankRow + 1
    return Square(file: file, rank: rank)
  }

  private func center(of square: Square, size: CGFloat) -> CGPoint {
    let column = model.isFlipped ? square.file - 1 : 9 - square.file
    let row = model.isFlipped ? 9 - square.rank : square.rank - 1
    let cell = size / 9
    return CGPoint(x: CGFloat(column) * cell + cell / 2, y: CGFloat(row) * cell + cell / 2)
  }

  private func squareColor(_ square: Square) -> SwiftUI.Color {
    let light = (square.file + square.rank).isMultiple(of: 2)
    return light
      ? SwiftUI.Color(red: 0.88, green: 0.69, blue: 0.39)
      : SwiftUI.Color(red: 0.79, green: 0.57, blue: 0.29)
  }

  private func squareAccessibilityLabel(
    _ square: Square, piece: Piece?, selected: Bool, destination: Bool, lastMove: Bool,
    checkedKing: Bool, cursor: Bool
  ) -> String {
    let rankNames = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
    var parts = ["\(square.file)\(rankNames[square.rank])"]
    if let piece {
      parts.append("\(piece.color == .sente ? "先手" : "後手")の\(pieceName(piece.kind))")
    } else {
      parts.append("空")
    }
    if selected { parts.append("選択中") }
    if destination { parts.append("移動先") }
    if lastMove { parts.append("最終手") }
    if checkedKing { parts.append("王手") }
    if cursor { parts.append("カーソル") }
    return parts.joined(separator: "、")
  }

  private func pieceName(_ kind: PieceKind) -> String {
    switch kind {
    case .pawn: "歩"
    case .lance: "香"
    case .knight: "桂"
    case .silver: "銀"
    case .gold: "金"
    case .bishop: "角"
    case .rook: "飛"
    case .king: "玉"
    case .promotedPawn: "と"
    case .promotedLance: "成香"
    case .promotedKnight: "成桂"
    case .promotedSilver: "成銀"
    case .horse: "馬"
    case .dragon: "龍"
    }
  }

  private func pieceSymbol(_ kind: PieceKind) -> String {
    switch kind {
    case .pawn: "歩"
    case .lance: "香"
    case .knight: "桂"
    case .silver: "銀"
    case .gold: "金"
    case .bishop: "角"
    case .rook: "飛"
    case .king: "玉"
    case .promotedPawn: "と"
    case .promotedLance: "成香"
    case .promotedKnight: "成桂"
    case .promotedSilver: "成銀"
    case .horse: "馬"
    case .dragon: "龍"
    }
  }
}
