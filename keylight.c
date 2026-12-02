// KeyLight — Cmd+F1 / Cmd+F2 → keyboard backlight down / up.
//
// A single CGEventTap that only listens for "system-defined" events
// (media/brightness keys), so normal typing never wakes this process.
// When the display-brightness key (F1/F2 top row) arrives while Command is
// held, the event is swallowed and replaced with the native keyboard
// illumination key, so macOS does the stepping and shows its usual HUD.
// Holding the key keeps stepping, like the volume keys.
//
// Plain C on CoreGraphics/CoreFoundation only (no AppKit, no Swift runtime)
// to keep the resident footprint as small as possible.

#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <unistd.h>

// NX key types (IOKit/hidsystem/ev_keymap.h)
enum {
    NX_KEYTYPE_BRIGHTNESS_UP = 2,
    NX_KEYTYPE_BRIGHTNESS_DOWN = 3,
    NX_KEYTYPE_ILLUMINATION_UP = 21,
    NX_KEYTYPE_ILLUMINATION_DOWN = 22,
};
#define NX_SYSDEFINED 14
#define NX_SUBTYPE_AUX_CONTROL_BUTTONS 8

// Undocumented CGEvent fields backing NSEvent's subtype / data1 / data2.
#define FIELD_SUBTYPE 99
#define FIELD_DATA1 149
#define FIELD_DATA2 150

// Hold-to-repeat timing, close to macOS's own volume/brightness keys.
#define REPEAT_DELAY 0.30    // seconds before repeating starts
#define REPEAT_INTERVAL 0.06 // one step every 60 ms while held
#define MAX_HOLD 5.0         // safety stop if a key-up is ever lost

static CFMachPortRef tap;
static int heldKey = -1;    // brightness key held with Command, or -1
static int heldIllum;       // illumination key we're repeating
static CFAbsoluteTime heldSince;
static CFRunLoopTimerRef repeatTimer;

static void postIllumination(int key, bool down) {
    int state = down ? 0xA : 0xB;
    CGEventRef e = CGEventCreate(NULL);
    if (!e) return;
    CGEventSetType(e, NX_SYSDEFINED);
    CGEventSetFlags(e, (CGEventFlags)(state << 8));
    CGEventSetIntegerValueField(e, FIELD_SUBTYPE, NX_SUBTYPE_AUX_CONTROL_BUTTONS);
    CGEventSetIntegerValueField(e, FIELD_DATA1, (key << 16) | (state << 8));
    CGEventSetIntegerValueField(e, FIELD_DATA2, -1);
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
}

// One full press of the illumination key = one backlight step (+ HUD).
static void step(int illumKey) {
    postIllumination(illumKey, true);
    postIllumination(illumKey, false);
}

static void stopRepeat(void) {
    heldKey = -1;
    if (repeatTimer) {
        CFRunLoopTimerSetNextFireDate(repeatTimer, INFINITY);
    }
}

static void onRepeat(CFRunLoopTimerRef t, void *info) {
    if (heldKey < 0) return;
    if (CFAbsoluteTimeGetCurrent() - heldSince > MAX_HOLD) { stopRepeat(); return; }
    step(heldIllum);
}

static CGEventRef callback(CGEventTapProxy proxy, CGEventType type,
                           CGEventRef event, void *info) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        CGEventTapEnable(tap, true);
        return event;
    }
    if (type != NX_SYSDEFINED ||
        CGEventGetIntegerValueField(event, FIELD_SUBTYPE) != NX_SUBTYPE_AUX_CONTROL_BUTTONS)
        return event;

    int64_t data1 = CGEventGetIntegerValueField(event, FIELD_DATA1);
    int key = (int)((data1 & 0xFFFF0000) >> 16);
    if (key != NX_KEYTYPE_BRIGHTNESS_UP && key != NX_KEYTYPE_BRIGHTNESS_DOWN)
        return event;
    bool isDown = ((data1 & 0xFF00) >> 8) == 0xA;

    // Already handling this key: swallow its repeats, stop on release
    // (even if Command was let go first).
    if (key == heldKey) {
        if (!isDown) stopRepeat();
        return NULL;
    }

    bool cmd = (CGEventGetFlags(event) & kCGEventFlagMaskCommand) ||
               (CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState) & kCGEventFlagMaskCommand);
    if (!isDown || !cmd) return event;

    heldKey = key;
    heldIllum = key == NX_KEYTYPE_BRIGHTNESS_UP ? NX_KEYTYPE_ILLUMINATION_UP
                                                : NX_KEYTYPE_ILLUMINATION_DOWN;
    heldSince = CFAbsoluteTimeGetCurrent();
    step(heldIllum);  // immediate single step on press, then repeat while held
    CFRunLoopTimerSetNextFireDate(repeatTimer, heldSince + REPEAT_DELAY);
    return NULL;      // swallow the display-brightness event
}

static bool installTap(void) {
    tap = CGEventTapCreate(kCGHIDEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                           CGEventMaskBit(NX_SYSDEFINED), callback, NULL);
    if (!tap) return false;
    CFRunLoopSourceRef src = CFMachPortCreateRunLoopSource(NULL, tap, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), src, kCFRunLoopCommonModes);
    CFRelease(src);
    CGEventTapEnable(tap, true);
    return true;
}

int main(void) {
    // Ask for Accessibility once, then keep trying to create the tap until it
    // is granted. (AXIsProcessTrusted() caches its answer per process, so
    // polling it can stay false forever after the user flips the switch.)
    const void *k[] = { kAXTrustedCheckOptionPrompt }, *v[] = { kCFBooleanTrue };
    CFDictionaryRef opts = CFDictionaryCreate(NULL, k, v, 1, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    AXIsProcessTrustedWithOptions(opts);
    CFRelease(opts);

    bool warned = false;
    while (!installTap()) {
        if (!warned) { fputs("KeyLight: waiting for Accessibility permission…\n", stderr); warned = true; }
        sleep(3);
    }
    fputs("KeyLight: active\n", stderr);

    // One repeating timer, parked at "never" until a key is held.
    repeatTimer = CFRunLoopTimerCreate(NULL, INFINITY, REPEAT_INTERVAL, 0, 0, onRepeat, NULL);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), repeatTimer, kCFRunLoopCommonModes);

    CFRunLoopRun();
    return 0;
}
