#pragma once
#import <UIKit/UIKit.h>
@class PSSpecifier;
@interface PSViewController : UIViewController
- (PSSpecifier *)specifier;
- (id)parentController;
@end
