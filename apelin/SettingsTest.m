// On-device counterpart to tests/ai-settings-contract-test.py (no Python required).
#import <Foundation/Foundation.h>
#include <assert.h>

static NSString *readText(NSString *path) {
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    assert(text);
    return text;
}
static void checkEnglish(NSString *text) {
    assert([text isKindOfClass:NSString.class]);
    assert([text rangeOfString:@"[\u3400-\u9fff]" options:NSRegularExpressionSearch].location == NSNotFound);
}
static void checkFields(void) {
    NSArray *items = [NSDictionary dictionaryWithContentsOfFile:@"Preferences/Resources/Root.plist"][@"items"];
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    NSUInteger connections = 0;
    for (NSDictionary *row in items) {
        if (row[@"key"]) fields[row[@"key"]] = row;
        if (row[@"keyboard"]) assert([row[@"keyboard"] isKindOfClass:NSString.class]);
        if (row[@"validValues"]) {
            assert([row[@"validValues"] count] == [row[@"validTitles"] count]);
            assert([row[@"validValues"] containsObject:row[@"default"]]);
        }
        if ([row[@"id"] isEqual:@"ve.ai.connection"]) connections++;
        assert(!([row[@"key"] isEqual:@"AIToken"] && [row[@"cell"] isEqual:@"PSEditTextCell"]));
        for (NSString *key in @[@"label", @"footerText", @"placeholder", @"validTitles"]) {
            id value = row[key];
            if ([value isKindOfClass:NSString.class]) checkEnglish(value);
            else for (NSString *title in value) checkEnglish(title);
        }
    }
    assert(connections == 1);
    NSNumber *enabled = fields[@"AIEnabled"][@"default"];
    assert(enabled && CFGetTypeID((__bridge CFTypeRef)enabled) == CFBooleanGetTypeID() && !enabled.boolValue);
    NSDictionary *defaults = @{@"AIMode":@"observe", @"AIProvider":@"cloudflare", @"AIModel":@"clef",
                               @"AISystemOneModel":@"jev-latest", @"AITimeout":@2, @"AIThreshold":@0.9};
    for (NSString *key in defaults) assert([fields[key][@"default"] isEqual:defaults[key]]);
    assert(([fields[@"AIProvider"][@"validValues"] isEqual:@[@"cloudflare", @"systemone"]]));
    for (NSString *key in @[@"AIModel", @"AIAccountID"]) assert([fields[key][@"aiProvider"] isEqual:@"cloudflare"]);
    assert([fields[@"AISystemOneModel"][@"aiProvider"] isEqual:@"systemone"]);
}
static void checkSources(void) {
    NSMutableArray *paths = [@[@"Preferences/Controllers/VeRootListController.m",
        @"Preferences/Controllers/VePromptEditorController.m", @"Manager/VEAIPolicy.m"] mutableCopy];
    for (NSString *file in [[NSFileManager defaultManager] enumeratorAtPath:@"Tweak/Target"]) {
        if ([file hasSuffix:@".m"]) [paths addObject:[@"Tweak/Target" stringByAppendingPathComponent:file]];
    }
    assert(paths.count > 3);
    NSRegularExpression *literal = [NSRegularExpression regularExpressionWithPattern:@"@\"([^\"\n]*)\"" options:0 error:NULL];
    assert(literal);
    for (NSString *path in paths) {
        NSString *text = readText(path);
        for (NSTextCheckingResult *match in [literal matchesInString:text options:0 range:NSMakeRange(0, text.length)])
            checkEnglish([text substringWithRange:[match rangeAtIndex:1]]);
    }
}
int main(void) {
    @autoreleasepool {
        checkFields();
        checkSources();
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:@"Preferences/Resources/Info.plist"];
        NSString *version = nil;
        for (NSString *line in [readText(@"control") componentsSeparatedByString:@"\n"]) {
            if ([line hasPrefix:@"Version: "]) { version = [line substringFromIndex:9]; break; }
        }
        assert(version && [info[@"CFBundleVersion"] isEqual:version] && [info[@"CFBundleShortVersionString"] isEqual:version]);
        printf("AI settings and version %s passed\n", version.UTF8String);
    }
    return 0;
}
