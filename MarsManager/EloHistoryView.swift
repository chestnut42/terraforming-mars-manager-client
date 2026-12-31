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
        .frame(height: 220)
        // By default the row separator starts where the centered text does.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

private struct EloChart: View {
    /// With more games than this the dots would merge into the line.
    private static let maxDots = 20

    /// Never empty. Games are spaced evenly: only their order matters on the graph, not the dates.
    let games: [EloHistoryEntry]
    /// Index in `values` of the game described in the header.
    @State private var active: Int

    init(games: [EloHistoryEntry]) {
        self.games = games
        _active = State(initialValue: games.count)
    }

    /// The Elo before the first game, then the Elo after each one, so `values[i]` is the result of game `i`
    /// counting from 1, and the line shows the change of every game, including the first.
    private var values: [Int] { [games[0].oldElo] + games.map(\.newElo) }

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
        let game = games[active - 1]
        // Columns of equal width, so the values don't move around while dragging.
        return HStack(alignment: .top, spacing: 8) {
            labelled("Date", alignment: .leading) {
                Text(date(of: game))
            }
            if let place = place(of: game) {
                labelled("Place", alignment: .center) {
                    Text(place)
                }
            }
            labelled("Elo", alignment: .trailing) {
                HStack(spacing: 6) {
                    change(game.newElo - game.oldElo)
                    Text(verbatim: "\(game.newElo)")
                        .fontWeight(.semibold)
                }
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func labelled(_ title: String, alignment: HorizontalAlignment,
                          @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            value()
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
        .accessibilityElement(children: .combine)
    }

    private var chart: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { index, elo in
                LineMark(x: .value("Game", index), y: .value("Elo", elo))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .accessibilityLabel(index == 0 ? "Before these games" : date(of: games[index - 1]))
                    .accessibilityValue("\(elo)")
            }

            if games.count <= Self.maxDots {
                ForEach(1...games.count, id: \.self) { index in
                    PointMark(x: .value("Game", index), y: .value("Elo", values[index]))
                        .symbolSize(25)
                        .accessibilityHidden(true)
                }
            }

            PointMark(x: .value("Game", active), y: .value("Elo", values[active]))
                .symbolSize(120)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.tint)
        .chartXScale(domain: 0...games.count, range: .plotDimension(padding: 8))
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
        .chartGesture { proxy in
            // Holding before dragging leaves plain swipes to the table, so it can still be scrolled.
            SpatialTapGesture()
                .onEnded { activate(at: $0.location, in: proxy) }
                .exclusively(before: LongPressGesture(minimumDuration: 0.2)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        if case .second(_, let drag?) = value {
                            activate(at: drag.location, in: proxy)
                        }
                    })
        }
    }

    /// Makes the game closest to the touch active.
    private func activate(at location: CGPoint, in proxy: ChartProxy) {
        guard let x: Double = proxy.value(atX: location.x) else { return }
        active = min(max(Int(x.rounded()), 1), games.count)
    }

    private func date(of game: EloHistoryEntry) -> String {
        game.finishedAt.formatted(date: .abbreviated, time: .omitted)
    }

    /// For example "1st" or "2nd (tie)", or nil when the backend doesn't send the place.
    private func place(of game: EloHistoryEntry) -> String? {
        guard let place = game.place, place > 0 else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .ordinal
        guard let ordinal = formatter.string(from: place as NSNumber) else { return nil }
        return game.tie == true ? "\(ordinal) (tie)" : ordinal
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
