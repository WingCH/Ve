//
//  SearchSorter.m
//  Vē
//
//  Created by Alexandra Aurora Göttlicher
//

#import "SearchSorter.h"

@implementation SearchSorter
/**
 * Returns an array of specifiers sorted with a search term.
 *
 * @return The specifiers array.
 */
- (NSArray *)getSpecifiers {
    NSMutableArray* specifiers = [[NSMutableArray alloc] init];
    NSArray<Log *> *logs = [self listRows];
    if (!logs) return nil;
    NSString *term = [self.object lowercaseString];
    [specifiers addObject:[PSSpecifier groupSpecifierWithName:@"Search Results"]];

    for (Log *log in logs) {
        if ([log.title.lowercaseString containsString:term] || [log.content.lowercaseString containsString:term]) {
            [specifiers addObject:[self createSpecifierForLog:log]];
        }
    }

    return specifiers;
}
@end
