// KeyLight — Cmd+F1 / Cmd+F2 → keyboard backlight down / up.
//
// How it works: a single CGEventTap that only listens for "system-defined"
// events (media/brightness keys). Normal typing never wakes this process.
// When the display-brightness key (F1/F2 top row) arrives while Command is
// held, the event is swallowed and replaced with the native keyboard
// illumination key, so macOS does the stepping and shows its usual HUD.

import AppKit
import ApplicationServices

// NX key types (IOKit/hidsystem/ev_keymap.h)
let NX_KEYTYPE_BRIGHTNESS_UP: Int32 = 2
let NX_KEYTYPE_BRIGHTNESS_DOWN: Int32 = 3
let NX_KEYTYPE_ILLUMINATION_UP: Int32 = 21
let NX_KEYTYPE_ILLUMINATION_DOWN: Int32 = 22
let NX_SYSDEFINED: UInt32 = 14
let NX_SUBTYPE_AUX_CONTROL_BUTTONS: Int16 = 8

var tap: CFMachPort?

func postIllumination(_ key: Int32, keyState: Int) {
    // keyState: 0xA = down, 0xB = up. Low bit of data1 = repeat flag.
    let isDown = keyState == 0xA
    let flags = NSEvent.ModifierFlags(rawValue: isDown ? 0xA00 : 0xB00)
    let data1 = Int((key << 16) | Int32(keyState << 8))
    guard let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                      modifierFlags: flags, timestamp: 0,
                                      windowNumber: 0, context: nil,
                                      subtype: NX_SUBTYPE_AUX_CONTROL_BUTTONS,
                                      data1: data1, data2: -1),
          let cg = ev.cgEvent else { return }
    cg.post(tap: .cghidEventTap)
}

let callback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    guard type.rawValue == NX_SYSDEFINED,
          let ns = NSEvent(cgEvent: event),
          ns.subtype.rawValue == NX_SUBTYPE_AUX_CONTROL_BUTTONS else {
        return Unmanaged.passUnretained(event)
    }
    let key = Int32((ns.data1 & 0xFFFF_0000) >> 16)
    guard key == NX_KEYTYPE_BRIGHTNESS_UP || key == NX_KEYTYPE_BRIGHTNESS_DOWN,
          event.flags.contains(.maskCommand)
            || CGEventSource.flagsState(.hidSystemState).contains(.maskCommand) else {
        return Unmanaged.passUnretained(event)
    }
    let keyState = (ns.data1 & 0x0000_FF00) >> 8
    postIllumination(key == NX_KEYTYPE_BRIGHTNESS_UP ? NX_KEYTYPE_ILLUMINATION_UP
                                                     : NX_KEYTYPE_ILLUMINATION_DOWN,
                     keyState: keyState)
    return nil // swallow the display-brightness event
}

func installTap() -> Bool {
    let mask = CGEventMask(1) << CGEventMask(NX_SYSDEFINED)
    guard let t = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
                                    options: .defaultTap, eventsOfInterest: mask,
                                    callback: callback, userInfo: nil) else { return false }
    tap = t
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
    CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
    CGEvent.tapEnable(tap: t, enable: true)
    return true
}

// Ask for Accessibility once, then keep trying to create the tap until it is
// granted. (AXIsProcessTrusted() caches its answer per process, so polling it
// can stay false forever after the user flips the switch; tapCreate doesn't.)
let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
_ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
var warned = false
while !installTap() {
    if !warned {
        FileHandle.standardError.write("KeyLight: waiting for Accessibility permission…\n".data(using: .utf8)!)
        warned = true
    }
    sleep(3)
}
FileHandle.standardError.write("KeyLight: active\n".data(using: .utf8)!)
CFRunLoopRun()
