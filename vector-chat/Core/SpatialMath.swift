import CoreGraphics
import Foundation
import simd

enum SpatialMath {
    /// Apple NearbyInteraction uses a right-handed coordinate system:
    /// +x = right, +y = up, -z = straight ahead.
    static func azimuth(of direction: SIMD3<Float>) -> Float {
        atan2(direction.x, -direction.z)
    }

    static func elevation(of direction: SIMD3<Float>) -> Float {
        let len = simd_length(direction)
        let y = len > 0.0001 ? direction.y / len : direction.y
        return asin(clamp(y, min: -1, max: 1))
    }

    static func offAxisAngle(of direction: SIMD3<Float>) -> Float {
        let len = simd_length(direction)
        let negZ = len > 0.0001 ? (-direction.z / len) : -direction.z
        return acos(clamp(negZ, min: -1, max: 1))
    }

    static func degrees(_ radians: Float) -> Float {
        radians * 180 / .pi
    }

    static func radians(_ degrees: Float) -> Float {
        degrees * .pi / 180
    }

    static func normalized(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        let len = simd_length(vector)
        guard len > 0.0001 else {
            return SIMD3<Float>(0, 0, -1)
        }
        return vector / len
    }

    static func smoothDirection(
        previous: SIMD3<Float>?,
        current: SIMD3<Float>,
        alpha: Float = 0.35
    ) -> SIMD3<Float> {
        let target = normalized(current)
        guard let previous else { return target }
        let prev = normalized(previous)

        // When vectors are nearly opposite, snap slightly toward target to avoid zero-length cancellation.
        if simd_dot(prev, target) < -0.95 {
            return target
        }

        let t = clamp(alpha, min: 0, max: 1)
        let blended = prev * (1 - t) + target * t
        guard simd_length(blended) > 0.0001 else {
            return target
        }
        return simd_normalize(blended)
    }

    static func smoothDistance(
        previous: Float?,
        current: Float,
        alpha: Float = 0.35
    ) -> Float {
        guard let previous else { return max(0, current) }
        let t = clamp(alpha, min: 0, max: 1)
        return max(0, previous * (1 - t) + current * t)
    }

    /// Maps UWB direction onto a 2D SwiftUI radar offset where straight ahead (-z) is UP (-y).
    static func radarOffset(
        distance: Float,
        direction: SIMD3<Float>,
        maxRange: Float,
        radarRadius: CGFloat
    ) -> CGPoint {
        guard maxRange > 0, radarRadius > 0 else { return .zero }

        let dir = normalized(direction)
        let clampedDistance = min(max(distance, 0), maxRange)
        let normalizedRadius = clampedDistance / maxRange

        let x = dir.x * normalizedRadius
        let y = dir.z * normalizedRadius // -z (front) maps to -y (top of radar)

        var point = CGPoint(
            x: CGFloat(x) * radarRadius,
            y: CGFloat(y) * radarRadius
        )

        let length = hypot(point.x, point.y)
        if length > radarRadius {
            let ratio = radarRadius / length
            point.x *= ratio
            point.y *= ratio
        }
        return point
    }

    /// Projects relative azimuth/elevation angles onto a viewport. Returns nil if the target is behind the camera.
    static func fallbackViewportPoint(
        azimuth: Float,
        elevation: Float,
        horizontalFOVDegrees: Float = 58,
        verticalFOVDegrees: Float = 74,
        viewportSize: CGSize
    ) -> CGPoint? {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return nil }
        guard abs(azimuth) < .pi / 2 else { return nil }

        let halfHFOV = radians(horizontalFOVDegrees / 2)
        let halfVFOV = radians(verticalFOVDegrees / 2)

        guard abs(azimuth) <= halfHFOV * 1.15,
              abs(elevation) <= halfVFOV * 1.15 else {
            return nil
        }

        let normX = tan(azimuth) / tan(halfHFOV)
        let normY = -tan(elevation) / tan(halfVFOV)

        let x = viewportSize.width * (0.5 + CGFloat(normX) * 0.5)
        let y = viewportSize.height * (0.5 + CGFloat(normY) * 0.5)
        return CGPoint(x: x, y: y)
    }

    /// Rotates a vector around the vertical (+y) axis so turning the viewer right shifts targets left.
    static func rotateHorizontal(direction: SIMD3<Float>, byYawRadians yaw: Float) -> SIMD3<Float> {
        let c = cos(yaw)
        let s = sin(yaw)
        let x = direction.x * c + direction.z * s
        let z = -direction.x * s + direction.z * c
        return normalized(SIMD3<Float>(x, direction.y, z))
    }

    private static func clamp(_ value: Float, min lower: Float, max upper: Float) -> Float {
        Swift.max(lower, Swift.min(upper, value))
    }
}
