#import "PhoneRumbleFallback.h"
#import <GameController/GameController.h>
#import <objc/runtime.h>
#import <stdatomic.h>

static _Atomic(BOOL) gForcePhoneRumble;
static IMP gOriginalHaptics;
static BOOL gInstalled;

typedef id (*DmHapticsGetter)(id, SEL);

/// Swizzled `-[GCController haptics]`: return nil only while the fork option is on, so the engine host's
/// configure() (dm/host/haptics_apple.m, patch 0556) finds no controller channel and adds the phone engine.
static id dm_force_phone_haptics(id self, SEL _cmd) {
    if (atomic_load_explicit(&gForcePhoneRumble, memory_order_relaxed)) return nil;
    DmHapticsGetter original = (DmHapticsGetter)gOriginalHaptics;
    return original ? original(self, _cmd) : nil;
}

static void install_if_needed(void) {
    if (gInstalled) return;
    Class cls = [GCController class];
    if (!cls) return;
    Method method = class_getInstanceMethod(cls, sel_registerName("haptics"));
    if (!method) return;
    gOriginalHaptics = method_setImplementation(method, (IMP)dm_force_phone_haptics);
    gInstalled = YES;
}

void ibuilder_set_force_phone_rumble(BOOL enabled) {
    if (enabled) install_if_needed();
    atomic_store_explicit(&gForcePhoneRumble, enabled ? YES : NO, memory_order_relaxed);
}

BOOL ibuilder_force_phone_rumble(void) {
    return atomic_load_explicit(&gForcePhoneRumble, memory_order_relaxed) ? YES : NO;
}
