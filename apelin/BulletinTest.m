// Exercise the actual runtime selectors, not just the SDK declarations.
// This never publishes a bulletin, touches Ve's database or uses the network.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import "../Manager/Log.h"

static BOOL verify(id bulletin, BOOL expectsSound) {
    Log *log = [[Log alloc] initWithBulletin:bulletin identifier:1];
    return [log.content isEqual:@"Synthetic local reminder"] &&
           [log.bundleIdentifier isEqual:@"invalid.ve.synthetic"] &&
           log.playSound == expectsSound;
}

int main(void) {
    @autoreleasepool {
        if (!dlopen("/System/Library/PrivateFrameworks/BulletinBoard.framework/BulletinBoard", RTLD_NOW)) return 1;
        id bulletin = [NSClassFromString(@"BBBulletin") new];
        if (!bulletin) return 2;
        [bulletin setValue:@"invalid.ve.synthetic" forKey:@"sectionID"];
        [bulletin setValue:@"Synthetic local reminder" forKey:@"message"];
        if ([bulletin respondsToSelector:NSSelectorFromString(@"playSound")]) {
            if (!verify(bulletin, [[bulletin valueForKey:@"playSound"] boolValue])) return 3;
        } else {
            if (!verify(bulletin, NO)) return 4;
            if ([bulletin respondsToSelector:NSSelectorFromString(@"setSound:")]) {
                id sound = [NSClassFromString(@"BBSound") new];
                if (!sound) return 5;
                [bulletin setValue:sound forKey:@"sound"];
                if (!verify(bulletin, YES)) return 6;
            }
        }
        puts("Device bulletin conversion and sound metadata passed");
        return 0;
    }
}
