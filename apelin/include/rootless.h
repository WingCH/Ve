#pragma once
#import <Foundation/Foundation.h>
#import <dlfcn.h>

// Apelin-only adapter for Utils/JailbreakPath.h. Never persist a resolved root.
static inline NSString *VEApelinPath(NSString *path) {
#if APELIN_BOOTSTRAP_ROOTLESS
    return [@"/var/jb" stringByAppendingString:path];
#elif APELIN_BOOTSTRAP_ROOTHIDE
    static NSString *root;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        static char anchor;
        Dl_info info;
        if (!dladdr(&anchor, &info) || !info.dli_fname) return;
        NSString *image = @(info.dli_fname);
        for (NSString *dir = image.stringByDeletingLastPathComponent; dir.length > 1;
             dir = dir.stringByDeletingLastPathComponent) {
            if ([dir.lastPathComponent hasPrefix:@".jbroot-"]) {
                root = dir;
                break;
            }
        }
        // Images loaded through a symlink can lack a .jbroot- ancestor.
        if (!root) root = [image.stringByDeletingLastPathComponent stringByAppendingPathComponent:@".jbroot"];
    });
    return [root stringByAppendingString:path];
#else
#error Missing Apelin bootstrap
#endif
}
#define ROOT_PATH_NS_VAR(path) VEApelinPath(path)
