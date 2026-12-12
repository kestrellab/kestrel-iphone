import CoreMotion

/// The top edge of the phone points at the TV, like the nose of a Wii Remote.
///
/// Two uses, both for player 1 only: the libretro sensor interface (accelerometer and gyroscope, which the core asks
/// for), and aiming the Wii pointer with the phone, like a Wii Remote's camera or Dolphin's IMU IR mode. Device motion
/// runs only while one of them is in use.
final class WiiPhoneMotion {
    static let shared = WiiPhoneMotion()
    private let motion = CMMotionManager()
    private var enabled = false
    private var paused = false
    private var requested: Set<UInt32> = []
    private let lock = NSLock()

    // MARK: Aiming

    /// Turning the phone this far left or right of the reference (radians) reaches the picture's left or right edge.
    static let aimYawRange = 25.0 * Double.pi / 180
    /// Tilting the top edge this far up or down (radians) reaches the picture's top or bottom edge.
    static let aimPitchRange = 15.0 * Double.pi / 180
    /// How far the smoothed pointer moves toward the phone's aim each frame (1 follows it exactly).
    static let aimSmoothing: Float = 0.35
    /// Moves smaller than this (a fraction of the picture) are held still, so a steady hand's tremor doesn't shake the
    /// cursor. Larger moves keep going, less this much, so nothing jumps.
    static let aimDeadZone: Float = 0.004

    private var aiming = false
    /// The attitude that points at the middle of the picture: the first sample after device motion starts, and the
    /// attitude when the player recenters.
    private var reference: (yaw: Double, pitch: Double)?
    private var recenterRequested = false
    private var smoothed: SIMD2<Float>?
    private var output: SIMD2<Float>?

    func configure(enabled: Bool, paused: Bool = false) {
        lock.withLock {
            self.enabled = enabled
            self.paused = paused
            if !enabled {
                requested.removeAll()
                aiming = false
            }
            update()
        }
    }

    /// Aiming the pointer with the phone, while phone motion is on (`configure`).
    func setAiming(_ aiming: Bool) {
        lock.withLock {
            let starts = aiming && enabled && !self.aiming
            self.aiming = aiming && enabled
            // Device motion may already be running for the sensors: aiming starts from where the phone points now.
            if starts { recenterRequested = true }
            update()
        }
    }

    /// The phone's attitude now becomes the middle of the picture: the player points at the middle of the TV and taps.
    /// Taken now when device motion has a sample (also from the paused game's menu), otherwise from the next sample.
    func recenter() {
        lock.withLock {
            if aiming, motion.isDeviceMotionActive, let attitude = motion.deviceMotion?.attitude {
                reference = (attitude.yaw, attitude.pitch)
                recenterRequested = false
                smoothed = nil
                output = nil
            } else {
                recenterRequested = true
            }
        }
    }

    func request(port: UInt32, action: UInt32) -> Bool {
        lock.withLock {
            // A friend's phone joined as a controller sends its own motion (`RemotePads`).
            if port > 0 { return action < 4 && RemotePads.shared.pad(Int(port)) != nil }
            guard port == 0, enabled, motion.isDeviceMotionAvailable, action < 4 else { return false }
            if action % 2 == 0 { requested.insert(action) } else { requested.remove(action - 1) }
            update()
            return true
        }
    }

    /// Sensors run while the core reads them and the game plays. Aiming keeps them running while the game is paused
    /// too: device motion's yaw starts from an arbitrary direction each time it starts, so stopping it would lose the
    /// reference the player centred, and the menu's Recenter needs it running.
    private func update() {
        let needed = enabled && motion.isDeviceMotionAvailable && (aiming || (!paused && !requested.isEmpty))
        if needed {
            if !motion.isDeviceMotionActive {
                motion.deviceMotionUpdateInterval = 1 / 60.0
                motion.startDeviceMotionUpdates()
                reference = nil
                smoothed = nil
                output = nil
            }
        } else if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
    }

    /// Where the phone points, 0...1 across the game picture from its top left corner, or nil when it isn't aiming
    /// (off, paused, or no sample yet). Called on the emulation thread once a frame.
    func aim() -> (x: Float, y: Float)? {
        lock.withLock {
            guard enabled, aiming, !paused, let attitude = motion.deviceMotion?.attitude else { return nil }
            // Held flat, the top edge points along the device's y axis. Core Motion's Euler angles turn about the
            // vertical (yaw), then the device's x axis (pitch), then its y axis (roll): roll spins the phone about
            // the direction it points, so yaw and pitch alone say where it points, however the phone is twisted.
            let yaw = attitude.yaw, pitch = attitude.pitch
            if reference == nil || recenterRequested {
                reference = (yaw, pitch)
                recenterRequested = false
                smoothed = nil
                output = nil
            }
            guard let reference else { return nil }
            var turn = yaw - reference.yaw
            if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
            let tilt = pitch - reference.pitch
            // Yaw grows turning left and pitch grows tipping the top edge up; the picture's x grows right, y down.
            let target = SIMD2<Float>(Float(0.5 - 0.5 * turn / Self.aimYawRange), Float(0.5 - 0.5 * tilt / Self.aimPitchRange))
                .clamped(lowerBound: SIMD2(repeating: 0), upperBound: SIMD2(repeating: 1))
            let filtered = smoothed.map { $0 + (target - $0) * Self.aimSmoothing } ?? target
            smoothed = filtered
            var shown = output ?? filtered
            for axis in 0..<2 {
                let move = filtered[axis] - shown[axis]
                if abs(move) > Self.aimDeadZone { shown[axis] += move - (move > 0 ? Self.aimDeadZone : -Self.aimDeadZone) }
            }
            output = shown
            return (shown.x, shown.y)
        }
    }

    func value(port: UInt32, id: UInt32) -> Float {
        if port > 0 {
            // The same axes as this phone's below, from the joined phone's report.
            guard id < 6, let pad = RemotePads.shared.pad(Int(port)), let r = pad.gyro else { return 0 }
            let a = pad.accel
            switch id {
            case 0: return a.x
            case 1: return a.y
            case 2: return -a.z
            case 3: return -r.x
            case 4: return -r.y
            default: return r.z
            }
        }
        guard port == 0, id < 6 else { return 0 }
        let sample: CMDeviceMotion? = lock.withLock {
            guard enabled, !paused, requested.contains(id < 3 ? 0 : 2) else {
                return nil
            }
            return motion.deviceMotion
        }
        guard let sample else { return 0 }
        let a = sample.userAcceleration, g = sample.gravity, r = sample.rotationRate
        switch id {
        case 0: return Float(a.x + g.x)
        case 1: return Float(a.y + g.y)
        case 2: return Float(-a.z - g.z)
        case 3: return Float(-r.x)
        case 4: return Float(-r.y)
        case 5: return Float(r.z)
        default: return 0
        }
    }
}
