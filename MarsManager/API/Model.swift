//
//  Model.swift
//  MarsManager
//
//  Created by Andrei Makarych on 13/08/2024.
//

import Foundation
import UIKit

enum Color: String, Codable, CaseIterable {
    case blue = "BLUE"
    case red = "RED"
    case yellow = "YELLOW"
    case green = "GREEN"
    case black = "BLACK"
    case purple = "PURPLE"
    case orange = "ORANGE"
    case pink = "PINK"
    case bronze = "BRONZE"
}

enum GameStatus: String, Codable, CaseIterable {
    case inProgress = "GAME_STATUS_IN_PROGRESS"
    case awaitsInput = "GAME_STATUS_AWAITS_INPUT"
    case finished = "GAME_STATUS_FINISHED"
}

enum Board: String, Codable, CaseIterable {
    case random = "RANDOM"
    case tharsis = "THARSIS"
    case hellas = "HELLAS"
    case elysium = "ELYSIUM"
}

struct User: Codable, Equatable {
    let id: String
    let nickname: String
    let color: Color
    let elo: Int
}

struct Game: Codable, Equatable {
    let playUrl: URL
    let playersCount: Int
    let status: GameStatus
}

struct LoginRequest: Codable, Equatable {}

struct LoginResponse: Codable, Equatable {
    let user: User
}

struct GetGamesResponse: Codable, Equatable {
    let games: [Game]
}

struct SearchRequest: Codable, Equatable {
    let search: String
}

struct SearchResponse: Codable, Equatable {
    let users: [User]
}

struct CreateGameRequest: Codable, Equatable {
    let players: [String]
    let board: Board
    let corporateEra: Bool
    let prelude: Bool
    let venusNext: Bool
    let solarPhase: Bool
    let colonies: Bool
}

struct CreateGameResponse: Codable, Equatable {}

struct UpdateDeviceTokenRequest: Codable, Equatable {
    let deviceToken: Data
}

struct UpdateDeviceTokenResponse: Codable, Equatable {}

struct GetMeResponse: Codable, Equatable {
    let user: User
}

struct UpdateMeRequest: Codable, Equatable {
    let nickname: String
    let color: Color
}

struct UpdateMeResponse: Codable, Equatable {
    let user: User
}

struct GetLeaderboardResponse: Codable, Equatable {
    let users: [User]
}

/// Elo before and after one rated game.
struct EloHistoryEntry: Decodable, Equatable {
    let finishedAt: Date
    let oldElo: Int
    let newElo: Int
    /// Place in the game, starting from 1. Nil until the backend sends it.
    let place: Int?
    /// Whether the place is shared with another player.
    let tie: Bool?
    
    private enum CodingKeys: String, CodingKey {
        case finishedAt, oldElo, newElo, place, tie
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        oldElo = try container.decode(Int.self, forKey: .oldElo)
        newElo = try container.decode(Int.self, forKey: .newElo)
        place = try container.decodeIfPresent(Int.self, forKey: .place)
        tie = try container.decodeIfPresent(Bool.self, forKey: .tie)
        
        // The backend sends from 0 to 9 fractional digits. They don't matter here, so they are dropped.
        let string = try container.decode(String.self, forKey: .finishedAt)
        let wholeSeconds = string.replacing(/\.\d+/, with: "")
        guard let date = try? Date(wholeSeconds, strategy: .iso8601) else {
            throw DecodingError.dataCorruptedError(forKey: .finishedAt, in: container,
                                                   debugDescription: "invalid date: \(string)")
        }
        finishedAt = date
    }
}

struct GetEloHistoryResponse: Decodable, Equatable {
    let entries: [EloHistoryEntry]
}
