import CoreGraphics
import Foundation
import simd

/// Puts places of a model onto the paper.
struct Lens: Sendable {
    /// How far away one looks from, in reaches of the model. Near enough to feel its depth, and too far for a wide angle.
    private static let distance: Float = 5.2
    /// The room around the model, as a part of the paper.
    private static let margin: Float = 0.9

    let right, up, back: Place
    let center: Place
    let distance: Float
    /// Pixels for a unit at the distance of the center, times that distance.
    let focus: Float
    let middle: SIMD2<Float>

    /// - Parameter size: Of the picture, in pixels.
    init(_ model: Model, from view: Viewpoint, pose: ModelPose = .rest, size: CGSize) {
        let room = model.room(in: pose)
        let (yaw, pitch) = (Float(view.yaw) * .pi / 180, Float(view.pitch) * .pi / 180)
        back = Place(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        right = Place(cos(yaw), 0, -sin(yaw))
        up = simd_cross(back, right)
        center = room.center
        distance = model.reach * Self.distance
        let low = Float(abs(model.view.pitch)) * .pi / 180
        // It keeps this size whatever way it is turned, so what counts is how far it reaches around its upright axis.
        let (half, height) = (room.girth, room.height / 2 * cos(low) + room.girth * sin(low))
        focus = min(Float(size.width) / 2 / half, Float(size.height) / 2 / height) * Self.margin * model.zoom * distance
        middle = SIMD2(Float(size.width), Float(size.height)) / 2
    }

    var eye: Place { center + back * distance }

    /// Pixels from the top left corner, and how far away it is.
    func pixel(_ place: Place) -> SIMD3<Float> {
        let from = place - center, depth = distance - simd_dot(from, back), scale = focus / depth
        return SIMD3(middle.x + simd_dot(from, right) * scale, middle.y - simd_dot(from, up) * scale, depth)
    }

    /// The way from the eye through a pixel.
    func ray(through pixel: SIMD2<Float>) -> Place {
        simd_normalize(right * ((pixel.x - middle.x) / focus) - up * ((pixel.y - middle.y) / focus) - back)
    }
}
