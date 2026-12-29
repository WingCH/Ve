//
//  DateSorter.m
//  Vē
//
//  Created by Alexandra Aurora Göttlicher
//

#import "DateSorter.h"
#import "../../../../Preferences/PreferenceKeys.h"

@implementation DateSorter
- (NSArray *)getSpecifiers {
    NSArray<Log *> *rows = [self listRows];
    if (!rows) return nil;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kPreferencesIdentifier];
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = [defaults boolForKey:kPreferenceKeyUseAmericanDateFormat] ? @"MM.dd.yyyy" : @"dd.MM.yyyy";
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSMutableArray *days = [NSMutableArray array];
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    // Keep first-seen section order and the original order inside each day.
    for (Log *row in rows) {
        id day = row.date ? (id)[calendar startOfDayForDate:row.date] : NSNull.null;
        NSMutableArray *group = groups[day];
        if (!group) {
            [days addObject:day];
            groups[day] = group = [NSMutableArray array];
        }
        [group addObject:row];
    }
    NSMutableArray *specifiers = [NSMutableArray arrayWithCapacity:rows.count + days.count];
    for (id day in days) {
        NSString *title;
        if (day == NSNull.null) title = @"Unknown date";
        else if ([calendar isDateInToday:day]) title = @"Today";
        else if ([calendar isDateInYesterday:day]) title = @"Yesterday";
        else title = [formatter stringFromDate:day];
        [specifiers addObject:[PSSpecifier groupSpecifierWithName:title]];
        for (Log *row in groups[day]) [specifiers addObject:[self createSpecifierForLog:row]];
    }
    return specifiers;
}
@end
