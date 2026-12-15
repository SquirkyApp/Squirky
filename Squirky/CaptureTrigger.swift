import Foundation

/// Wait briefly to distinguish a single shortcut from two physical presses.
final class DeskCaptureTrigger {
    private var pending: DispatchWorkItem?
    private var token: UUID?
    private let interval: TimeInterval
    private let single: () -> Void
    private let double: () -> Void

    init(interval: TimeInterval, single: @escaping () -> Void, double: @escaping () -> Void) {
        self.interval = interval
        self.single = single
        self.double = double
    }

    func press() {
        if pending != nil {
            cancel()
            double()
            return
        }
        let request = UUID()
        token = request
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.token == request else { return }
            self.pending = nil
            self.token = nil
            self.single()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
    }

    func cancel() {
        pending?.cancel()
        pending = nil
        token = nil
    }
}
