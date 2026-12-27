import CoreMotion
import Foundation
import simd

@MainActor
final class DeviceMotionService {
    private let motionManager = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "vectorchat.devicemotion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
        return queue
    }()

    var onGravityUpdate: ((SIMD3<Float>) -> Void)?

    var isAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    private(set) var isRunning = false

    func start() {
        guard !isRunning, motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 20.0
        motionManager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
            guard error == nil, let g = motion?.gravity else { return }
            let vector = SIMD3<Float>(Float(g.x), Float(g.y), Float(g.z))
            Task { @MainActor [weak self] in
                self?.onGravityUpdate?(vector)
            }
        }
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        motionManager.stopDeviceMotionUpdates()
        isRunning = false
    }

    deinit {
        motionManager.stopDeviceMotionUpdates()
    }
}
