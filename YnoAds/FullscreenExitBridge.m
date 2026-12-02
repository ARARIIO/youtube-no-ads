#import <AVKit/AVKit.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

typedef void (^YnoadsExitCompletion)(BOOL success, NSError *error);
typedef void (*YnoadsExitIMP)(id receiver, SEL command, BOOL animated, YnoadsExitCompletion completion);
typedef void (*YnoadsStopIMP)(id receiver, SEL command);

static YnoadsExitIMP ynoadsOriginalExit = NULL;
static YnoadsStopIMP ynoadsOriginalStop = NULL;
static CFAbsoluteTime ynoadsKeepPictureUntil = 0;

static void ynoadsExit(id receiver, SEL command, BOOL animated, YnoadsExitCompletion completion) {
    YnoadsExitCompletion wrapped = ^(BOOL success, NSError *error) {
        BOOL leaving = UIApplication.sharedApplication.applicationState != UIApplicationStateActive;
        if (!success && leaving) {
            ynoadsKeepPictureUntil = CFAbsoluteTimeGetCurrent() + 2;
            NSLog(@"ynoads: pip-exit rewritten");
            if (completion) {
                completion(YES, nil);
            }
            return;
        }
        NSLog(@"ynoads: pip-exit success=%d", success);
        if (completion) {
            completion(success, error);
        }
    };
    ynoadsOriginalExit(receiver, command, animated, wrapped);
}

static void ynoadsStop(id receiver, SEL command) {
    if (CFAbsoluteTimeGetCurrent() < ynoadsKeepPictureUntil) {
        NSLog(@"ynoads: pip-stop ignored");
        return;
    }
    ynoadsOriginalStop(receiver, command);
}

void YnoadsInstallFullscreenExitBridge(void) {
    Class playerClass = NSClassFromString(@"AVPlayerViewController");
    SEL exitSelector = NSSelectorFromString(@"exitFullScreenAnimated:completionHandler:");
    Method exitMethod = class_getInstanceMethod(playerClass, exitSelector);
    if (exitMethod) {
        ynoadsOriginalExit = (YnoadsExitIMP)method_getImplementation(exitMethod);
        method_setImplementation(exitMethod, (IMP)ynoadsExit);
        NSLog(@"ynoads: pip-swizzle exit installed");
    } else {
        NSLog(@"ynoads: pip-swizzle exit missing");
    }

    SEL stopSelector = NSSelectorFromString(@"stopPictureInPicture");
    Method stopMethod = class_getInstanceMethod(playerClass, stopSelector);
    if (stopMethod) {
        ynoadsOriginalStop = (YnoadsStopIMP)method_getImplementation(stopMethod);
        method_setImplementation(stopMethod, (IMP)ynoadsStop);
        NSLog(@"ynoads: pip-swizzle stop installed");
    } else {
        NSLog(@"ynoads: pip-swizzle stop missing");
    }
}
