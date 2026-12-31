import CryptoKit
import Foundation

/// What iPhone and watch tell each other. The sign-in itself only travels as the answer to a question of the watch;
/// what iOS keeps for later contains nothing but a fingerprint of it.
enum WatchWire {
    static let stamp = "stamp", ask = "ask", account = "account", snapshot = "snapshot", face = "face", ping = "ping"
    static func stamp(_ account: ChatAccess.Account) -> String {
        SHA256.hash(data: Data((account.base + "\n" + account.token + "\n" + account.userID).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
