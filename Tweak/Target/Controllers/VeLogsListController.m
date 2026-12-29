//
//  VeLogsListController.m
//  Vē
//
//  Created by Alexandra Aurora Göttlicher
//

#import "VeLogsListController.h"
#import <Preferences/PSSpecifier.h>
#import "../../../Manager/LogManager.h"
#import "../../../Manager/Log.h"
#import "Sorter/ApplicationSorter.h"
#import "Sorter/DateSorter.h"
#import "Sorter/SearchSorter.h"
#import "../Controllers/Cells/VeLogCell.h"
#import "VeDetailListController.h"
#import "../../../Preferences/PreferenceKeys.h"

@interface VeLogsListController ()
@property(nonatomic, strong) dispatch_queue_t logLoadQueue;
@property(nonatomic) BOOL refreshScheduled;
@property(nonatomic) BOOL forceDiskRead;
@property(nonatomic, strong) UIActivityIndicatorView *loadingIndicator;
@property(nonatomic, strong) NSArray *loadedSpecifiers;
@property(nonatomic) BOOL loadingLogs;
@property(nonatomic) BOOL reloadPending;
@property(nonatomic) NSUInteger reloadGeneration;
@end

@implementation VeLogsListController
/**
 * Sets up the controller's view.
 */
- (void)viewDidLoad {
    [super viewDidLoad];

    load_preferences();

    [self setSearchController:[[UISearchController alloc] init]];
    [[[self searchController] searchBar] setDelegate:self];
    self.searchController.searchBar.placeholder = @"Search";
    self.searchController.searchBar.accessibilityLabel = @"Search";
    [[self searchController] setObscuresBackgroundDuringPresentation:NO];
    [[self navigationItem] setSearchController:[self searchController]];

    [self setPullToRefreshControl:[[UIRefreshControl alloc] init]];
    [[self pullToRefreshControl] addTarget:self action:@selector(handlePullToRefresh) forControlEvents:UIControlEventValueChanged];
    [[self pullToRefreshControl] setTintColor:[UIColor labelColor]];
    [[self table] setRefreshControl:[self pullToRefreshControl]];

    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("codes.wingchan.ve.logs.load",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    self.logLoadQueue = queue;
    self.loadingIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.loadingIndicator.hidesWhenStopped = YES;
    self.table.backgroundView = self.loadingIndicator;
}

/**
 * Sets up the filter button.
 *
 * The filter button needs to be set up after the view has loaded.
 * Otherwise the default "Edit" button will override it.
 *
 * @param animated
 */
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];

    [self setFilterButton:[[UIButton alloc] init]];
    [[self filterButton] setImage:[[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"] imageWithConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:23 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];
    [[self filterButton] setTintColor:[UIColor systemBlueColor]];

    [self createFilterButtonMenu];

    [self setItem:[[UIBarButtonItem alloc] initWithCustomView:[self filterButton]]];
    [[self navigationItem] setRightBarButtonItem:[self item]];
    // Prepare rows during the navigation transition, not after it completes.
    [self reloadSpecifiers];
}

/**
 * Creates the remove button's menu.
 */
- (void)createFilterButtonMenu {
    __weak typeof(self) weakSelf = self;
    UIAction* applicationSortingAction = [UIAction actionWithTitle:kPreferenceKeySortingApplication image:nil identifier:nil handler:^(__kindof UIAction* _Nonnull action) {
        pfSorting = kPreferenceKeySortingApplication;
        [preferences setObject:pfSorting forKey:kPreferenceKeySorting];
        [weakSelf createFilterButtonMenu];
        [weakSelf reloadSpecifiers];
    }];
    UIAction* dateSortingAction = [UIAction actionWithTitle:kPreferenceKeySortingDate image:nil identifier:nil handler:^(__kindof UIAction* _Nonnull action) {
        pfSorting = kPreferenceKeySortingDate;
        [preferences setObject:pfSorting forKey:kPreferenceKeySorting];
        [weakSelf createFilterButtonMenu];
        [weakSelf reloadSpecifiers];
    }];

    if ([pfSorting isEqualToString:kPreferenceKeySortingApplication]) {
        [applicationSortingAction setState:UIMenuElementStateOn];
    } else if ([pfSorting isEqualToString:kPreferenceKeySortingDate]) {
        [dateSortingAction setState:UIMenuElementStateOn];
    }

    UIMenu* menu = [UIMenu menuWithTitle:@"" children:@[applicationSortingAction, dateSortingAction]];

    [[self filterButton] setMenu:menu];
    [[self filterButton] setShowsMenuAsPrimaryAction:YES];
    self.filterButton.accessibilityLabel = @"Filter";
}

/**
 * Applies the filter button when the app entered the foreground.
 *
 * The filter button is overridden by the default edit button again when the app enters the foreground.
 *
 * @param notification
 */
- (void)applicationDidBecomeActive:(NSNotification *)notification {
    [super applicationDidBecomeActive:notification];
    [[self navigationItem] setRightBarButtonItem:[self item]];
}

/**
 * Reloads the specifiers via pull to refresh.
 */
- (void)handlePullToRefresh {
    self.forceDiskRead = YES;
    [self reloadSpecifiers];
}

/**
 * Reloads the specifiers when the search button was tapped.
 *
 * @param searchBar
 */
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [self reloadSpecifiers];
}

/**
 * Resets the search bar text when the cancel button was tapped.
 *
 * @param searchBar
 */
- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    // The search bar's text is actually cleared by default when the cancel button is clicked.
    // However, it's not cleared before the specifiers are reloaded, so the search results are still shown.
    [[[self searchController] searchBar] setText:@""];
    [self reloadSpecifiers];
}

/**
 * Sets up the specifiers.
 *
 * @return The specifiers.
 */
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self.loadedSpecifiers mutableCopy] ?: [NSMutableArray array];
    return _specifiers;
}

- (void)veLogsChanged:(NSNotification *)notification {
    // One notification can produce several rapid AI, trace and forwarding updates.
    if (!self.isViewLoaded || !self.view.window || self.refreshScheduled) return;
    self.refreshScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self.refreshScheduled = NO;
        if (self.view.window) [self reloadSpecifiers];
    });
}

- (void)reloadSpecifiers {
    if (!self.logLoadQueue) return;
    self.reloadGeneration++;
    if (self.loadingLogs) {
        self.reloadPending = YES;
        return;
    }
    self.loadingLogs = YES;
    NSUInteger generation = self.reloadGeneration;
    NSString *sorting = [pfSorting copy];
    NSString *search = [self.searchController.searchBar.text copy];
    if (search.length) sorting = kPreferenceKeySortingSearch;
    BOOL forceRead = self.forceDiskRead;
    self.forceDiskRead = NO;
    if (!self.loadedSpecifiers) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (self.loadingLogs && !self.loadedSpecifiers) [self.loadingIndicator startAnimating];
        });
    }
    dispatch_async(self.logLoadQueue, ^{
        if (forceRead) [AbstractSorter clearListCache];
        id sorter = nil;
        if ([sorting isEqualToString:kPreferenceKeySortingApplication]) sorter = [[ApplicationSorter alloc] initWithObject:nil];
        else if ([sorting isEqualToString:kPreferenceKeySortingSearch]) sorter = [[SearchSorter alloc] initWithObject:search];
        else sorter = [[DateSorter alloc] initWithObject:nil];
        NSArray *loaded = [sorter getSpecifiers];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.loadingLogs = NO;
            NSString *currentSearch = self.searchController.searchBar.text ?: @"";
            NSString *currentSort = currentSearch.length ? kPreferenceKeySortingSearch : pfSorting;
            BOOL sameQuery = [sorting isEqual:currentSort] && [(search ?: @"") isEqual:currentSearch];
            if (generation == self.reloadGeneration || sameQuery) {
                for (PSSpecifier *specifier in loaded) {
                    [specifier setTarget:self];
                    [specifier setProperty:NSStringFromSelector(@selector(removedSpecifier:)) forKey:PSDeletionActionKey];
                }
                self.loadedSpecifiers = loaded ?: @[[PSSpecifier groupSpecifierWithName:@"Unable to load notifications. Pull to retry."]];
                self->_specifiers = [self.loadedSpecifiers mutableCopy];
                [super reloadSpecifiers];
                [self.loadingIndicator stopAnimating];
                [self.pullToRefreshControl endRefreshing];
            }
            if (self.reloadPending) {
                self.reloadPending = NO;
                [self reloadSpecifiers];
            }
        });
    });
}

/**
 * Removes a log.
 *
 * Called when a specifier was removed.
 *
 * @param specifier The specifier that was removed.
 */
- (void)removedSpecifier:(PSSpecifier *)specifier {
    [[LogManager sharedInstance] removeLog:[specifier propertyForKey:@"log"]];
    [self reloadSpecifiers];
}

/**
 * Prevents the specifiers from reloading on resume.
 *
 * @return Whether to reload the specifiers on resume.
 */
- (BOOL)shouldReloadSpecifiersOnResume {
    return NO;
}

/**
 * Loads the user's preferences.
 */
static void load_preferences() {
    preferences = [[NSUserDefaults alloc] initWithSuiteName:kPreferencesIdentifier];

    [preferences registerDefaults:@{
        kPreferenceKeySorting: kPreferenceKeySortingDefaultValue
    }];

    pfSorting = [preferences objectForKey:kPreferenceKeySorting];
}
@end
