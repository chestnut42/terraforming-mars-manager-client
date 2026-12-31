//
//  LeaderboardController.swift
//  MarsManager
//
//  Created by Andrei on 21/10/2024.
//

import SwiftUI
import UIKit


class LeaderboardUserCell: UITableViewCell {
    @IBOutlet var nickname: UILabel!
    @IBOutlet var elo: UILabel!
    
    private let chevron = UIImageView(image: UIImage(
        systemName: "chevron.down",
        withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small)
    ))
    
    override func awakeFromNib() {
        super.awakeFromNib()
        chevron.tintColor = .tertiaryLabel
    }
    
    /// - Parameter isExpanded: nil when the row can't be expanded.
    func setExpanded(_ isExpanded: Bool?) {
        accessoryView = isExpanded == nil ? nil : chevron
        selectionStyle = isExpanded == nil ? .none : .default
        chevron.transform = isExpanded == true ? CGAffineTransform(rotationAngle: .pi) : .identity
        accessibilityTraits = isExpanded == nil ? .staticText : .button
        accessibilityHint = isExpanded.map { $0 ? "Hides Elo history" : "Shows Elo history" }
    }
}

class LeaderboardController: UITableViewController, APIHolder {
    var api: MarsAPIService?
    var data: [User]? {
        didSet {
            self.tableView.reloadData()
        }
    }
    
    private enum Row {
        case user(User)
        case history(EloHistoryModel)
    }
    
    private let historyCellID = "eloHistory"
    private var expanded: (userID: String, history: EloHistoryModel)?
    
    /// Leaderboard users, with the history row right after the expanded one.
    private var rows: [Row] {
        (self.data ?? []).flatMap { user -> [Row] in
            if let expanded, expanded.userID == user.id {
                return [.user(user), .history(expanded.history)]
            }
            return [.user(user)]
        }
    }
    
    private var historyIndexPath: IndexPath? {
        rows.firstIndex {
            if case .history = $0 { return true }
            return false
        }.map { IndexPath(row: $0, section: 0) }
    }
    
    /// Loading and error messages are shown as users without an id.
    private func canExpand(_ user: User) -> Bool {
        return !user.id.isEmpty
    }
    
    private func toggleHistory(for user: User) {
        let removed = historyIndexPath
        
        if expanded?.userID == user.id {
            expanded = nil
        } else {
            let history = EloHistoryModel { [api] in
                guard let api else {
                    throw APIError.undefined(message: "no api object is set")
                }
                do {
                    return try await api.getEloHistory(userID: user.id)
                } catch APIError.httpError(let status, let data) where status == 401 {
                    NotificationCenter.default.post(name: .authorizationFailed, object: nil, userInfo: nil)
                    throw APIError.httpError(status: status, data: data)
                }
            }
            expanded = (user.id, history)
            history.load()
        }
        
        let inserted = historyIndexPath
        tableView.performBatchUpdates {
            if let removed {
                tableView.deleteRows(at: [removed], with: .fade)
            }
            if let inserted {
                tableView.insertRows(at: [inserted], with: .fade)
            }
        } completion: { [weak self] _ in
            // The chart of one of the last users would otherwise open below the screen edge.
            guard let self, let inserted, inserted == self.historyIndexPath else { return }
            self.tableView.scrollToRow(at: inserted, at: .none, animated: true)
        }
        
        UIView.animate(withDuration: 0.25) {
            for case let cell as LeaderboardUserCell in self.tableView.visibleCells {
                guard let indexPath = self.tableView.indexPath(for: cell),
                      case .user(let user) = self.rows[indexPath.row] else { continue }
                cell.setExpanded(self.canExpand(user) ? self.expanded?.userID == user.id : nil)
            }
        }
    }
    
    
    private func reloadData() {
        self.expanded = nil
        self.data = [User(id: "", nickname: "loading", color: .blue, elo: 0)]
        self.processAsyc {
            guard let api = self.api else {
                throw APIError.undefined(message: "no api object is set")
            }
            
            do {
                self.data = try await api.getLeaderboard()
            } catch let error {
                self.data = [User(id: "", nickname: "error: \(error.localizedDescription)", color: .blue, elo: 0)]
                throw error
            }
        }
    }
    
    
    @objc func appDidBecomeActive(_ notification: Notification) {
        reloadData()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: historyCellID)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive(_:)), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        reloadData()
    }
    

    // MARK: - Table view data source

    override func numberOfSections(in tableView: UITableView) -> Int {
        // #warning Incomplete implementation, return the number of sections
        return 1
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return rows.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch rows[indexPath.row] {
        case .history(let history):
            let cell = tableView.dequeueReusableCell(withIdentifier: historyCellID, for: indexPath)
            cell.selectionStyle = .none
            cell.contentConfiguration = UIHostingConfiguration {
                // A new identity per user, so a reused cell doesn't keep the old selection.
                EloHistoryView(model: history).id(ObjectIdentifier(history))
            }
            return cell
        case .user(let user):
            let cell = tableView.dequeueReusableCell(withIdentifier: "leaderboardUser", for: indexPath)
            if let userCell = cell as? LeaderboardUserCell {
                userCell.nickname.text = user.nickname
                userCell.elo.text = "\(user.elo)"
                userCell.setExpanded(canExpand(user) ? expanded?.userID == user.id : nil)
            }
            return cell
        }
    }

    // MARK: - Table view delegate

    override func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        guard case .user(let user) = rows[indexPath.row], canExpand(user) else { return nil }
        return indexPath
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard case .user(let user) = rows[indexPath.row] else { return }
        toggleHistory(for: user)
    }

}
