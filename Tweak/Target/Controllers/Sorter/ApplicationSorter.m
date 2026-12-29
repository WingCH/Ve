//
//  ApplicationSorter.m
//  Vē
//
//  Created by Alexandra Aurora Göttlicher
//

#import "ApplicationSorter.h"

@implementation ApplicationSorter
- (NSArray *)getSpecifiers {
    NSArray<Log *> *rows = [self listRows];
    if (!rows) return nil;
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    for (Log *row in rows) {
        NSString *bundle = row.bundleIdentifier ?: @"";
        NSString *name = names[bundle];
        if (!name) names[bundle] = name = bundle.length ? [row getDisplayName] : @"SpringBoard";
        NSMutableArray *group = groups[name];
        if (!group) groups[name] = group = [NSMutableArray array];
        [group addObject:row];
    }
    NSMutableArray *sorted = [[groups.allKeys sortedArrayUsingSelector:@selector(compare:)] mutableCopy];
    if (groups[@"SpringBoard"]) {
        [sorted removeObject:@"SpringBoard"];
        [sorted addObject:@"SpringBoard"];
    }
    NSMutableArray *specifiers = [NSMutableArray arrayWithCapacity:rows.count + sorted.count];
    for (NSString *name in sorted) {
        [specifiers addObject:[PSSpecifier groupSpecifierWithName:name]];
        for (Log *row in groups[name]) [specifiers addObject:[self createSpecifierForLog:row]];
    }
    return specifiers;
}
@end
