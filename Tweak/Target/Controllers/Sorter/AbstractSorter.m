//
//  AbstractSorter.m
//  Vē
//
//  Created by Alexandra Aurora Göttlicher
//

#import "AbstractSorter.h"
#import "../VeDetailListController.h"
#import "../../Controllers/Cells/VeLogCell.h"

// Cache only list fields, never specifiers, controllers, API payloads or raw bulletins.
// A fresh controller can reuse the snapshot without inheriting another table's targets.
static NSCache *VEListCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 1;
        cache.totalCostLimit = 8 * 1024 * 1024;
    });
    return cache;
}

// Atomic JSON replacements can keep both the size and timestamp; include the inode.
static NSArray *VEListVersion(void) {
    NSString *logs = [LogManager logsPath];
    NSString *corrections = [logs.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"corrections.json"];
    NSMutableArray *version = [NSMutableArray arrayWithObjects:logs, NSLocale.currentLocale.localeIdentifier,
        NSCalendar.currentCalendar.calendarIdentifier, NSTimeZone.defaultTimeZone.name, nil];
    for (NSString *path in @[logs, corrections]) {
        NSError *error = nil;
        NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:path error:&error];
        if (!attrs) {
            if ([path isEqual:corrections] && error.code == NSFileReadNoSuchFileError) {
                [version addObject:NSNull.null];
                continue;
            }
            return nil;
        }
        [version addObjectsFromArray:@[attrs[NSFileSystemFileNumber], attrs[NSFileModificationDate], attrs[NSFileSize]]];
    }
    return [version copy];
}

@implementation AbstractSorter
+ (void)clearListCache {
    [VEListCache() removeAllObjects];
}

- (NSArray<Log *> *)listRows {
    NSArray *version = VEListVersion();
    NSArray *cached = version ? [VEListCache() objectForKey:version] : nil;
    if (cached) return cached;

    LogManager *manager = [LogManager sharedInstance];
    NSMutableDictionary *json = [manager getJson];
    if (!json) return nil;
    NSArray *logs = [manager getLogsFromJson:json];
    NSDateFormatter *parser = [NSDateFormatter new];
    parser.dateFormat = kLogInternalDateFormat;
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:logs.count];
    NSUInteger cost = 0;
    for (NSDictionary *entry in logs) {
        // Detail and deletion resolve by recordID. Keep the full object only for a legacy row without one.
        if (![entry[kLogKeyRecordID] length]) {
            [rows addObject:[Log logFromDictionary:entry]];
            version = nil;
            continue;
        }
        Log *row = [[Log alloc] initWithIdentifier:[entry[kLogKeyIdentifier] unsignedIntegerValue]
            bundleIdentifier:entry[kLogKeyBundleIdentifier] title:entry[kLogKeyTitle]
            content:entry[kLogKeyContent] andDate:[parser dateFromString:entry[kLogKeyDate]]];
        row.recordID = entry[kLogKeyRecordID];
        NSDictionary *info = entry[kLogKeyAI];
        if (info) row.aiInfo = @{ @"state": info[@"state"] ?: @"", @"decision": info[@"decision"] ?: @"" };
        NSDictionary *correction = entry[kLogKeyCorrection];
        if (correction) row.correction = @{@"should_forward": correction[@"should_forward"] ?: @NO};
        [rows addObject:row];
        cost += 768 + 2 * (row.title.length + row.content.length + row.bundleIdentifier.length);
    }
    NSArray *snapshot = [rows copy];
    if (version && [version isEqual:VEListVersion()]) {
        [VEListCache() setObject:snapshot forKey:version cost:cost];
    }
    return snapshot;
}
/**
 * Initializes the sorter.
 *
 * Any object can be passed that may be used to sort logs.
 * e.g. the search sorter uses the search string to sort logs based on the content.
 *
 * @param object The object that's used to sort logs with.
 *
 * @return The sorter.
 */
- (instancetype)initWithObject:(id)object {
    self = [super init];

    if (self) {
        [self setObject:object];
    }

    return self;
}

/**
 * Creates a specifier for a given log.
 *
 * @param log The log from which to create the specifier from.
 *
 * @return The specifier.
 */
- (PSSpecifier *)createSpecifierForLog:(Log *)log {
    PSSpecifier* specifier = [PSSpecifier preferenceSpecifierNamed:nil target:nil set:nil get:nil detail:[VeDetailListController class] cell:PSLinkCell edit:nil];
    [specifier setProperty:[VeLogCell class] forKey:@"cellClass"];
    [specifier setProperty:NSStringFromSelector(@selector(removedSpecifier:)) forKey:PSDeletionActionKey];
    [specifier setProperty:@(YES) forKey:@"enabled"];
    [specifier setProperty:@(80) forKey:@"height"];
    [specifier setProperty:log forKey:@"log"];
    if (log.recordID.length) [specifier setProperty:log.recordID forKey:@"id"];
    return specifier;
}
@end
