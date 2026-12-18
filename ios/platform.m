// iPhone-only pieces the Odin side calls (see src/platform.odin). Everything
// runs on the main thread: SDL's main callbacks run there on iOS.
//
// Haptics: Core Haptics, from lostlink (from Tiny Monopole's haptics.m). Each
// frame's taps (transients) and buzzes (continuous events) are played as one
// pattern (sq_haptic_events). SDL3 has no phone vibration on iOS: its
// haptic API there only drives game controllers.
//
// System gestures: iOS 13+ treats three-finger swipes and pinches as text
// editing shortcuts (undo, redo, copy, paste) and shows a banner for them.
// Squishy has no three-finger gestures, but a stray three-finger touch
// shouldn't pop an undo banner over the game, so we opt the game's view
// controller out. SDL already defers the screen-edge gestures
// (SDL_HINT_IOS_HIDE_HOME_INDICATOR, set in app.odin).

#import <AVFoundation/AVFoundation.h>
#import <CoreHaptics/CoreHaptics.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdbool.h>

static CHHapticEngine *engine;
static BOOL running;
static BOOL paused;

static void start_engine(void) {
    if (engine == nil || running || paused) return;
    NSError *err = nil;
    if ([engine startAndReturnError:&err]) {
        running = YES;
    } else {
        NSLog(@"haptics: can't start: %@", err);
    }
}

void sq_haptics_init(void) {
    if (engine != nil) return;
    if (!CHHapticEngine.capabilitiesForHardware.supportsHaptics) {
        NSLog(@"haptics: not supported on this device");
        return;
    }
    NSError *err = nil;
    engine = [[CHHapticEngine alloc] initAndReturnError:&err];
    if (engine == nil) {
        NSLog(@"haptics: no engine: %@", err);
        return;
    }
    engine.playsHapticsOnly = YES;
    engine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) {
        running = NO; // started again on the next haptic
    };
    engine.resetHandler = ^{
        running = NO;
        start_engine();
    };
    start_engine();
}

void sq_haptics_pause(bool p) {
    paused = p;
    if (engine == nil) return;
    if (p) {
        [engine stopWithCompletionHandler:nil];
        running = NO;
    } else {
        start_engine();
    }
}

// Matches game.Haptic (src/game/haptics.odin).
typedef struct {
    float intensity, sharpness;
    float at;  // s after now
    float dur; // s; 0 = a transient tap
} SqHaptic;

void sq_haptic_events(const SqHaptic *hs, int n) {
    if (engine == nil || paused || hs == NULL || n <= 0) return;
    start_engine();
    if (!running) return;
    NSMutableArray<CHHapticEvent *> *events = [NSMutableArray arrayWithCapacity:n];
    for (int k = 0; k < n; k++) {
        CHHapticEventParameter *i = [[CHHapticEventParameter alloc]
            initWithParameterID:CHHapticEventParameterIDHapticIntensity value:hs[k].intensity];
        CHHapticEventParameter *s = [[CHHapticEventParameter alloc]
            initWithParameterID:CHHapticEventParameterIDHapticSharpness value:hs[k].sharpness];
        CHHapticEvent *ev;
        if (hs[k].dur > 0) {
            ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                parameters:@[i, s] relativeTime:hs[k].at duration:hs[k].dur];
        } else {
            ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
                parameters:@[i, s] relativeTime:hs[k].at];
        }
        [events addObject:ev];
    }
    // Making the pattern's player can take a moment: off the main thread, in
    // order (one serial queue), so a hit never holds up the frame.
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("squishy.haptics", DISPATCH_QUEUE_SERIAL); });
    CHHapticEngine *eng = engine;
    dispatch_async(q, ^{
        NSError *e = nil;
        CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:events parameters:@[] error:&e];
        if (pattern == nil) return;
        id<CHHapticPatternPlayer> player = [eng createPlayerWithPattern:pattern error:&e];
        if (player == nil) return;
        [player startAtTime:CHHapticTimeImmediate error:&e];
    });
}

// UIKit asks a responder for editingInteractionConfiguration through a
// read-only property: a class opts out by overriding its getter. SDL owns the
// view controller and view classes, so we add the override to those classes
// at run time (class_replaceMethod adds it to that class only, leaving
// UIResponder alone).
static UIEditingInteractionConfiguration sq_no_editing(id self, SEL _cmd) {
    return UIEditingInteractionConfigurationNone;
}

static void opt_out(Class cls) {
    if (cls == Nil) return;
    SEL sel = @selector(editingInteractionConfiguration);
    Method m = class_getInstanceMethod([UIResponder class], sel);
    if (m == NULL) return;
    class_replaceMethod(cls, sel, (IMP)sq_no_editing, method_getTypeEncoding(m));
}

// `window` is SDL's UIWindow (SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER).
void sq_disable_editing_gestures(void *window) {
    UIWindow *w = (__bridge UIWindow *)window;
    if (w == nil) return;
    UIViewController *vc = w.rootViewController;
    if (vc == nil) return;
    opt_out([vc class]);
    opt_out([vc.view class]);
}

// The model identifier ("iPhone16,1"; in the simulator, the simulated one)
// and the screen's native scale, for points per inch (src/game/device.odin).
#include <sys/utsname.h>
void sq_device_model(char *buf, int n) {
    if (buf == NULL || n <= 0) return;
    buf[0] = 0;
    NSString *sim = NSProcessInfo.processInfo.environment[@"SIMULATOR_MODEL_IDENTIFIER"];
    if (sim != nil) {
        strlcpy(buf, sim.UTF8String, (size_t)n);
        return;
    }
    struct utsname u;
    if (uname(&u) == 0) strlcpy(buf, u.machine, (size_t)n);
}

float sq_native_scale(void) {
    return (float)UIScreen.mainScreen.nativeScale;
}

// Audio: how late sound reaches the ears (s): the route's output latency plus
// the IO buffer. Bluetooth headphones add a lot (their codec and radio
// buffer), and no app can take that away; this is for the debug overlay.
//
// Asking AVAudioSession is a round trip to the media server, which can stall
// the main thread now and then; the game asked every second (a suspect in
// Mark's every-so-often stutter, 2026-12-13). So it's asked once, then again
// only when the route changes (headphones in or out), off the main thread,
// and the game reads the cached answer.
static _Atomic float cached_latency = 0;
static _Atomic bool cached_bt = false;

static void measure_latency(void) {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    BOOL bt = NO;
    for (AVAudioSessionPortDescription *port in session.currentRoute.outputs) {
        NSString *type = port.portType;
        if ([type isEqualToString:AVAudioSessionPortBluetoothA2DP] ||
            [type isEqualToString:AVAudioSessionPortBluetoothLE] ||
            [type isEqualToString:AVAudioSessionPortBluetoothHFP]) {
            bt = YES;
        }
    }
    cached_bt = bt;
    cached_latency = (float)(session.outputLatency + session.IOBufferDuration);
}

float sq_audio_latency(bool *bluetooth) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
        dispatch_async(q, ^{ measure_latency(); });
        [[NSNotificationCenter defaultCenter]
            addObserverForName:AVAudioSessionRouteChangeNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                        (void)note;
                        dispatch_async(q, ^{ measure_latency(); });
                    }];
    });
    if (bluetooth) *bluetooth = cached_bt;
    return cached_latency;
}

// Memory (the LAG report's memory line, src/game/hitch.odin): the app's
// footprint as iOS counts it for the memory limit (phys_footprint, what
// Xcode's gauge shows and what jetsam kills on), in MB, and how much more
// it may use before it's killed (os_proc_available_memory, iOS 13+).
#include <mach/mach.h>
#include <os/proc.h>

double sq_memory_mb(double *avail_mb) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    double mb = 0;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS) {
        mb = (double)info.phys_footprint / (1024.0 * 1024.0);
    }
    if (avail_mb) *avail_mb = (double)os_proc_available_memory() / (1024.0 * 1024.0);
    return mb;
}
