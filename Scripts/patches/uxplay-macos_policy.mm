#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <dispatch/dispatch.h>
#include <stdio.h>

extern "C" void uxplay_set_accessory_policy(void);

extern "C" void uxplay_set_accessory_policy(void) {
    fprintf(stderr, "[policy] call: isMainThread=%d\n", (int)[NSThread isMainThread]);
    [NSApplication sharedApplication];
    BOOL ok = [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    fprintf(stderr, "[policy] setActivationPolicy(accessory)=%d now=%ld\n", (int)ok, (long)[NSApp activationPolicy]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        fprintf(stderr, "[policy] block fired\n");
        ProcessSerialNumber psn = {0, kCurrentProcess};
        TransformProcessType(&psn, kProcessTransformToUIElementApplication);
        BOOL ok2 = [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        fprintf(stderr, "[policy] transform done ok=%d now=%ld\n", (int)ok2, (long)[NSApp activationPolicy]);
    });
}
