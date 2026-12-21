import AppKit

/// Menu-bar clock as the status button's own title.
///
/// The digits used to be drawn into a 2× bitmap and shown as the button image,
/// while the item width was set from the point size. The menu bar drew that
/// bitmap at its pixel size, so the glyphs were about twice as tall as the bar
/// and wider than the slot. The top was cropped (a 0 looked like a U) and the
/// right side was cropped down to a sliver. There is no blob in this item.
///
/// The title is laid out by the status button at the menu-bar font size, in a
/// variable-width slot. The system centers it in the bar, so the whole
/// `HH:MM:SS` (or the two-decimal amount) stays inside the item.
enum MenuBarDigits {
    static var font: NSFont {
        let bar = NSFont.menuBarFont(ofSize: 0)
        let size = bar.pointSize > 0 ? bar.pointSize : NSFont.systemFontSize
        return NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
    }
}
