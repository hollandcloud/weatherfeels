import Foundation

/// Poll just after wall-clock boundaries, including the top of every hour. NWS can
/// publish later; subsequent polls keep checking without promising an upstream deadline.
enum ObservationRefresh {
    static func delay(after date: Date, interval: TimeInterval) -> TimeInterval {
        let interval = max(60, interval)
        let seconds = date.timeIntervalSince1970
        let next = (floor((seconds - 60) / interval) + 1) * interval + 60
        return max(1, next - seconds)
    }
}
