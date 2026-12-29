#pragma once
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, PSCellType) {
    PSGroupCell = 0, PSLinkCell = 1, PSTitleValueCell = 4,
    PSStaticTextCell = 7, PSButtonCell = 13
};
FOUNDATION_EXPORT NSString *const PSDeletionActionKey;

@interface PSSpecifier : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, assign) id target;
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set
                                    get:(SEL)get detail:(Class)detail cell:(PSCellType)type edit:(Class)edit;
+ (instancetype)emptyGroupSpecifier;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (id)propertyForKey:(NSString *)key;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

@interface PSTableCell : UITableViewCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier;
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier;
@end
