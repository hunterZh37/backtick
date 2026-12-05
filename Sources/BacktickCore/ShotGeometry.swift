import CoreGraphics

public enum ShotGeometry {
    /// A selection smaller than this (in points) on either side counts as a click and cancels.
    public static let minDragPoints: CGFloat = 4

    /// Converts a selection in screen-local AppKit points (origin bottom-left)
    /// to image pixels (origin top-left).
    public static func pixelRect(points r: CGRect, screenHeight: CGFloat, scale: CGFloat) -> CGRect {
        CGRect(x: r.minX * scale,
               y: (screenHeight - r.maxY) * scale,
               width: r.width * scale,
               height: r.height * scale).integral
    }

    public static func isClick(_ r: CGRect) -> Bool {
        r.width < minDragPoints || r.height < minDragPoints
    }
}
