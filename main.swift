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

// Hold-to-repeat timing, close to macOS's own volume/brightness keys.
let repeatDelay: TimeInterval = 0.30    // wait before repeating starts
let repeatInterval: TimeInterval = 0.06 // one step every 60 ms while held
let maxHold: TimeInterval = 5           // safety stop if a key-up is ever lost

func postIllumination(_ key: Int32, down: Bool) {
    let keyState: Int32 = down ? 0xA : 0xB
    let data1 = Int((key << 16) | (keyState << 8))
    guard let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                      modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(keyState) << 8),
                                      timestamp: 0, windowNumber: 0, context: nil,
                                      subtype: NX_SUBTYPE_AUX_CONTROL_BUTTONS,
                                      data1: data1, data2: -1),
          let cg = ev.cgEvent else { return }
    cg.post(tap: .cghidEventTap)
}

/// One full press of the illumination key = one backlight step (+ HUD).
func step(_ illumKey: Int32) {
    postIllumination(illumKey, down: true)
    postIllumination(illumKey, down: false)
}

// The brightness key currently held with Command, and its repeat timer.
var heldKey: Int32?
var repeatTimer: Timer?

func stopRepeat() {
    repeatTimer?.invalidate()
    repeatTimer = nil
    heldKey = nil
}

func startRepeat(_ illumKey: Int32) {
    let started = Date()
    repeatTimer = Timer(fire: started.addingTimeInterval(repeatDelay),
                        interval: repeatInterval, repeats: true) { _ in
        if Date().timeIntervalSince(started) > maxHold { stopRepeat(); return }
        step(illumKey)
    }
    RunLoop.current.add(repeatTimer!, forMode: .common)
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
    guard key == NX_KEYTYPE_BRIGHTNESS_UP || key == NX_KEYTYPE_BRIGHTNESS_DOWN else {
        return Unmanaged.passUnretained(event)
    }
    let isDown = (ns.data1 & 0x0000_FF00) >> 8 == 0xA

    // Already handling this key: swallow its repeats, stop on release
    // (even if Command was let go first).
    if heldKey == key {
        if !isDown { stopRepeat() }
        return nil
    }

    guard isDown, event.flags.contains(.maskCommand)
            || CGEventSource.flagsState(.hidSystemState).contains(.maskCommand) else {
        return Unmanaged.passUnretained(event)
    }
    stopRepeat() // in case the other brightness key was still held
    let illumKey = key == NX_KEYTYPE_BRIGHTNESS_UP ? NX_KEYTYPE_ILLUMINATION_UP
                                                   : NX_KEYTYPE_ILLUMINATION_DOWN
    heldKey = key
    step(illumKey)          // immediate single step on press
    startRepeat(illumKey)   // then keep stepping while held
    return nil              // swallow the display-brightness event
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
