import CoreGraphics

/// Screen geometry of a text field in the app in front (the drag-out drop target uses it).
public enum FieldFrame {
    /// Visible part of a text field: the field clipped to its scroll view and window (either may be nil).
    public static func visible(field: CGRect, scrollArea: CGRect?, window: CGRect?) -> CGRect? {
        var v = field
        for clip in [scrollArea, window].compactMap({ $0 }) { v = v.intersection(clip) }
        return v.isNull || v.width < 1 || v.height < 1 ? nil : v
    }
}
