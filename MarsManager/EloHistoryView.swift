//
//  EloHistoryView.swift
//  MarsManager
//

import Charts
import Observation
import SwiftUI

/// Loads and holds the Elo history shown under one leaderboard row.
@MainActor
@Observable
final class EloHistoryModel {
    enum State {
        case loading
        case loaded([EloHistoryEntry])
        case failed(String)
    }

    /// More games than this are unreadable on a phone, so only the latest ones are drawn.
    static let maxGames = 50

    private(set) var state: State = .loading
    @ObservationIgnored private let fetch: () async throws -> [EloHistoryEntry]

    /// - Parameter fetch: returns games ordered from oldest to newest.
    init(fetch: @escaping () async throws -> [EloHistoryEntry]) {
        self.fetch = fetch
    }

    func load() {
        state = .loading
        Task {
            do {
                state = .loaded(Array(try await fetch().suffix(Self.maxGames)))
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

struct EloHistoryView: View {
    let model: EloHistoryModel

    var body: some View {
        // Every state has the same height, so the table row doesn't jump when loading ends.
        Group {
            switch model.state {
            case .loading:
                ProgressView()
            case .loaded(let games) where games.isEmpty:
                Text("No rated games yet")
                    .foregroundStyle(.secondary)
            case .loaded(let games):
                EloChart(games: games)
            case .failed(let message):
                VStack(spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                    Button("Try Again") { model.load() }
                        .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 200)
        // By default the row separator starts where the centered text does.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

private struct EloChart: View {
    /// Never empty. Games are spaced evenly: only their order matters, not the dates.
    let games: [EloHistoryEntry]
    @State private var rawSelection: Int?

    /// The Elo before the first game, then the Elo after each one, so `values[i]` is the result of game `i`
    /// counting from 1, and the line shows the same total change as the header.
    private var values: [Int] { [games[0].oldElo] + games.map(\.newElo) }
    private var lastIndex: Int { games.count }

    private var selection: Int? {
        rawSelection.map { min(max($0, 1), lastIndex) }
    }

    private var yDomain: ClosedRange<Int> {
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let padding = max((high - low) / 10, 5)
        return (low - padding)...(high + padding)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            chart
        }
    }

    private var header: some View {
        HStack {
            if let selection {
                Text(age(of: selection))
                    .foregroundStyle(.secondary)
                Spacer()
                change(games[selection - 1].newElo - games[selection - 1].oldElo)
                Text(verbatim: "\(values[selection])")
                    .fontWeight(.semibold)
            } else {
                Text(games.count == 1 ? "Last game" : "Last \(games.count) games")
                    .foregroundStyle(.secondary)
                Spacer()
                change(values[lastIndex] - values[0])
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .lineLimit(1)
    }

    private var chart: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { index, elo in
                LineMark(x: .value("Game", index), y: .value("Elo", elo))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .accessibilityLabel(index == 0 ? "Before these games" : age(of: index))
                    .accessibilityValue("\(elo)")
            }

            if let selection {
                RuleMark(x: .value("Game", selection))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }

            // Marks the selected result, or the current Elo when nothing is selected.
            PointMark(x: .value("Game", selection ?? lastIndex),
                      y: .value("Elo", values[selection ?? lastIndex]))
                .symbolSize(70)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.tint)
        .chartXScale(domain: 0...lastIndex, range: .plotDimension(padding: 8))
        .chartYScale(domain: yDomain)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let elo = value.as(Int.self) {
                        Text(verbatim: "\(elo)")
                    }
                }
            }
        }
        .chartXSelection(value: $rawSelection)
    }

    private func age(of index: Int) -> String {
        switch lastIndex - index {
        case 0: return "Last game"
        case 1: return "1 game before"
        case let count: return "\(count) games before"
        }
    }

    private func change(_ delta: Int) -> some View {
        HStack(spacing: 2) {
            if delta != 0 {
                Image(systemName: delta > 0 ? "arrow.up" : "arrow.down")
                    .imageScale(.small)
                    .foregroundStyle(delta > 0 ? .green : .red)
            }
            Text(verbatim: delta > 0 ? "+\(delta)" : "\(delta)")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Change \(delta)")
    }
}
