import Foundation

/// Свежие времена, пути и отмены для уже найденной поездки.
/// Каждый поезд / автобус запрашивается отдельно по tripId; сам маршрут не меняется.
enum JourneyRefresher {
    struct Result {
        var journey: Journey
        var updated = 0
        var failed = 0
    }

    static func refresh(_ journey: Journey) async -> Result {
        let ids = Set(journey.rideLegs.compactMap(\.tripId))
        let fresh = await withTaskGroup(of: (String, Leg?).self) { group in
            for id in ids {
                group.addTask { (id, try? await APIClient.shared.trip(id: id)) }
            }
            var all: [String: Leg] = [:]
            for await (id, leg) in group { all[id] = leg }
            return all
        }

        var result = Result(journey: journey)
        for i in result.journey.legs.indices {
            let old = result.journey.legs[i]
            if old.isWalking {
                if i > 0 { result.journey.legs[i] = shifted(old, after: result.journey.legs[i - 1]) }
            } else if let id = old.tripId, let trip = fresh[id], let new = merge(old, with: trip) {
                result.journey.legs[i] = new
                result.updated += 1
            } else {
                result.failed += 1
            }
        }
        return result
    }

    /// Вырезать из всего рейса свою часть. Плановые времена и tripId не трогаем: по ним поездка узнаётся.
    private static func merge(_ old: Leg, with trip: Leg) -> Leg? {
        let stops = trip.stopovers ?? []
        guard let from = stops.firstIndex(where: {
            same($0.stop, old.origin) && $0.plannedDeparture == old.plannedDeparture
        }), let to = stops.indices.first(where: {
            $0 > from && same(stops[$0].stop, old.destination) && stops[$0].plannedArrival == old.plannedArrival
        }) else { return nil }

        let a = stops[from], b = stops[to]
        var leg = old
        leg.departure = a.departure ?? old.departure
        leg.departureDelay = a.departureDelay
        leg.departurePlatform = a.departurePlatform ?? old.departurePlatform
        leg.arrival = b.arrival ?? old.arrival
        leg.arrivalDelay = b.arrivalDelay
        leg.arrivalPlatform = b.arrivalPlatform ?? old.arrivalPlatform
        leg.stopovers = Array(stops[from...to])
        leg.cancelled = trip.isCancelled || a.cancelled == true || b.cancelled == true
        leg.realtime = trip.realtime
        leg.remarks = trip.remarks
        return leg
    }

    /// Путь мог смениться, а с ним и id площадки — тогда сверяем по названию
    private static func same(_ a: Stop?, _ b: Stop?) -> Bool {
        guard let a, let b else { return false }
        return (a.id != nil && a.id == b.id) || (a.name != nil && a.name == b.name)
    }

    /// Пешком идём сразу после прибытия, поэтому отрезок сдвигается вместе с ним
    private static func shifted(_ walk: Leg, after previous: Leg) -> Leg {
        guard let start = previous.arrival ?? previous.plannedArrival,
              let d = walk.departure ?? walk.plannedDeparture,
              let a = walk.arrival ?? walk.plannedArrival else { return walk }
        var leg = walk
        leg.departure = start
        leg.arrival = start.addingTimeInterval(a.timeIntervalSince(d))
        return leg
    }
}
