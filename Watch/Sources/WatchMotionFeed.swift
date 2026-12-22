import Foundation
import CoreMotion
import SerenaCore

/// The wrist's accelerometer during the smart window, turned into 30-s activity epochs (`ActivityCounter`) on a
/// background queue. Only finished epochs cross to the main actor, so the 25 Hz stream costs little CPU – the
/// system ends alarm sessions that use too much.
final class WatchMotionFeed: @unchecked Sendable {
    /// Samples per second. `ActivityCounter` weighs each sample by its interval, so the rate only sets the detail.
    static let hertz: Double = 25

    private let manager = CMMotionManager()
    private let queue: OperationQueue
    /// Touched only on `queue`.
    private var counter = ActivityCounter()
    /// Seconds from 1970 at boot: Core Motion stamps samples with the time since boot.
    private let bootTime: TimeInterval
    private let onEpochs: @Sendable ([ActivityEpoch]) -> Void

    init(onEpochs: @escaping @Sendable ([ActivityEpoch]) -> Void) {
        let queue = OperationQueue()
        queue.name = "at.binisoft.serena.motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        self.queue = queue
        self.onEpochs = onEpochs
        bootTime = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
    }

    /// Starts the updates; false when the watch has no accelerometer (the simulator).
    func start() -> Bool {
        guard manager.isAccelerometerAvailable else { return false }
        manager.accelerometerUpdateInterval = 1 / Self.hertz
        manager.startAccelerometerUpdates(to: queue) { [weak self] data, _ in
            guard let self, let data else { return }
            self.handle(data)
        }
        return true
    }

    /// Stops the updates and hands over the epoch in progress.
    func stop() {
        manager.stopAccelerometerUpdates()
        queue.addOperation { [weak self] in
            guard let self, let partial = self.counter.flush() else { return }
            self.onEpochs([partial])
        }
    }

    private func handle(_ data: CMAccelerometerData) {
        let a = data.acceleration
        let sample = AccelerationSample(time: Date(timeIntervalSince1970: bootTime + data.timestamp), x: a.x, y: a.y, z: a.z)
        if let epoch = counter.add(sample) {
            onEpochs([epoch])
        }
    }
}
