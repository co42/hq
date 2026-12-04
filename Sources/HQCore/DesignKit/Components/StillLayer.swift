import QuartzCore

/// A layer whose changes show at once: no implicit animations.
nonisolated class StillLayer: CALayer {
    override func action(forKey event: String) -> (any CAAction)? { nil }
}

/// A shape layer whose changes show at once.
nonisolated final class StillShapeLayer: CAShapeLayer {
    override func action(forKey event: String) -> (any CAAction)? { nil }
}
