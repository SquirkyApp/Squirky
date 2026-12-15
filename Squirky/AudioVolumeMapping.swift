import Foundation

/// Generic device dB mapping, plus the managed Samsung useful monitor dB range.
enum AudioVolumeMapping {
    /// Keyboard steps are equal gain ratios rather than equal slider distances.
    /// Keep the useful key range at -30...0 dB; the slider can still reach lower.
    static func managedPosition(after step: Double, from position: Double) -> Double {
        guard position.isFinite, step.isFinite else { return 0 }
        let current = min(1, max(0, position))
        guard step != 0 else { return current }
        if current == 0 && step < 0 { return 0 }
        let db = current > 0 ? managedDecibels(for: current) : -30
        let base = step > 0 ? max(-30, db) : db
        let target = min(0, base + step * 32) // 1/16 normal = 2 dB; 1/64 fine = 0.5 dB.
        return target <= -30 ? 0 : managedPosition(forDecibels: target)
    }

    static func managedDecibels(for position: Double) -> Double {
        guard position.isFinite, position > 0 else { return -30 }
        return -30 * (1 - min(1, position))
    }

    static func managedPosition(forDecibels value: Double) -> Double {
        guard value.isFinite, value > -30 else { return 0 }
        return min(1, (value + 30) / 30)
    }

    static func decibels(for position: Double, minimumDecibels: Double = -60, maximumDecibels: Double = 0) -> Double {
        let p = position.isFinite ? min(1, max(0, position)) : 0
        return minimumDecibels + p * (maximumDecibels - minimumDecibels)
    }

    static func position(forDecibels value: Double, minimumDecibels: Double = -60, maximumDecibels: Double = 0) -> Double {
        guard value.isFinite, maximumDecibels > minimumDecibels else { return 0 }
        return min(1, max(0, (value - minimumDecibels) / (maximumDecibels - minimumDecibels)))
    }

    static func amplitude(for position: Double, minimumDecibels: Double = -60) -> Double {
        guard position.isFinite else { return 0 }
        let value = min(1, max(0, position))
        guard value > 0 else { return 0 }
        let floor = minimumDecibels.isFinite ? min(0, max(-120, minimumDecibels)) : -30
        return pow(10, floor * (1 - value) / 20)
    }
}
