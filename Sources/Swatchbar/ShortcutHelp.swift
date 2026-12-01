import AppKit
import SwatchbarCore

/// Shortcuts the user can read and run. Items stay enabled so the menu is not a wall of grey labels.
enum ShortcutHelp {
    static func menu(target: MeterController) -> NSMenu {
        let menu = NSMenu(title: "Help")
        menu.autoenablesItems = false
        command(menu, "Show or Hide Swatchbar", "m", [.command, .option], #selector(MeterController.helpToggle), target, "Open or close the panel.")
        command(menu, "Pick Color", "p", [.command, .option], #selector(MeterController.helpPick), target, "The next click is saved and does not click through.")
        command(menu, "Cancel Pick", "\u{1b}", [], #selector(MeterController.helpCancelPick), target, "Leave pick mode without saving.")
        menu.addItem(.separator())
        command(menu, "Save Color", "s", [.command], #selector(MeterController.helpSave), target, "Save the color already under the pointer.")
        command(menu, "Copy Color as Text", "c", [.command, .shift], #selector(MeterController.helpCopyText), target, "Copy the reading, including # for hexadecimal.")
        command(menu, "Copy Color as Image", "c", [.command, .option], #selector(MeterController.helpCopyImage), target, "Copy a \(SwatchImage.side)×\(SwatchImage.side) swatch.")
        menu.addItem(.separator())
        command(menu, "Lock X", "x", [.command], #selector(MeterController.helpLockX), target, "Hold the horizontal position.")
        command(menu, "Lock Y", "y", [.command], #selector(MeterController.helpLockY), target, "Hold the vertical position.")
        command(menu, "Lock Position", "l", [.command], #selector(MeterController.helpLockPosition), target, "Hold both axes.")
        menu.addItem(.separator())
        command(menu, "Quit Swatchbar", "q", [.command], #selector(MeterController.helpQuit), target, "Quit the menu bar app.")
        return menu
    }

    private static func command(
        _ menu: NSMenu,
        _ title: String,
        _ key: String,
        _ modifiers: NSEvent.ModifierFlags,
        _ action: Selector,
        _ target: AnyObject,
        _ tip: String
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        item.isEnabled = true
        item.toolTip = tip
        menu.addItem(item)
    }
}
