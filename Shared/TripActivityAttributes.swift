import ActivityKit
import Foundation

/// Данные Live Activity (Dynamic Island и экран блокировки) для отслеживаемой поездки.
/// Файл общий для приложения и расширения виджетов.
struct TripActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var departure: Date
        var plannedDeparture: Date
        var arrival: Date
        var plannedArrival: Date
        var platform: String?
        var cancelled: Bool
        var realtime: Bool
    }

    var lineName: String
    var lineColor: String?
    var product: String
    var direction: String
    var fromName: String
    var toName: String
    var changes: Int
    /// Какая это поездка — чтобы не включить одну и ту же дважды
    var journeyKey: String?
}
