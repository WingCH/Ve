#pragma once
#import <objc/runtime.h>
extern void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original);
