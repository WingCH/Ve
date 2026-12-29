#pragma once
#import "PSViewController.h"
#import "PSSpecifier.h"

@interface PSListController : PSViewController {
@protected
    NSMutableArray *_specifiers;
}
@property(nonatomic, readonly) UITableView *table;
- (NSArray *)specifiers;
- (NSMutableArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (PSSpecifier *)specifierForID:(NSString *)identifier;
- (void)insertContiguousSpecifiers:(NSArray *)specifiers atIndex:(NSInteger)index;
- (void)reloadSpecifiers;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
@end
