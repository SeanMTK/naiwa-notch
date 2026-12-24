// Runs only on a disposable Actions runner with a copy of the published app.
// This driver supplies the two confirmations to the real Sparkle installer.
#import <Sparkle/Sparkle.h>
#import <AppKit/AppKit.h>
@interface Driver : NSObject <SPUUserDriver>
@end
@implementation Driver
- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest *)request reply:(void (^)(SUUpdatePermissionResponse *))reply { exit(11); }
- (void)showUserInitiatedUpdateCheckWithCancellation:(void (^)(void))cancel {}
- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item state:(SPUUserUpdateState *)state reply:(void (^)(SPUUserUpdateChoice))reply {
    NSLog(@"Found %@ (%@)", item.displayVersionString, item.versionString);
    if (![item.displayVersionString isEqual:@"0.2.4"]) exit(12);
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData *)data {}
- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError *)error {}
- (void)showUpdateNotFoundWithError:(NSError *)error acknowledgement:(void (^)(void))ack { NSLog(@"No update: %@",error);exit(13); }
- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))ack { NSLog(@"Failed: %@ %@",error,error.userInfo);exit(14); }
- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancel {}
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)length {}
- (void)showDownloadDidReceiveDataOfLength:(uint64_t)length {}
- (void)showDownloadDidStartExtractingUpdate { NSLog(@"Extracting"); }
- (void)showExtractionReceivedProgress:(double)progress {}
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply { NSLog(@"Ready"); reply(SPUUserUpdateChoiceInstall); }
- (void)showInstallingUpdateWithApplicationTerminated:(BOOL)terminated retryTerminatingApplication:(void (^)(void))retry { NSLog(@"Installing"); }
- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))ack { NSLog(@"Installed, relaunched=%d",relaunched);ack();exit(0); }
- (void)dismissUpdateInstallation {}
- (void)showUpdateInFocus {}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc!=2 || !getenv("GITHUB_ACTIONS")) return 1;
        [NSApplication sharedApplication];
        NSBundle *app=[NSBundle bundleWithPath:@(argv[1])];
        if (![app.bundleIdentifier isEqual:@"local.naifrog.room"] || ![[app objectForInfoDictionaryKey:@"CFBundleShortVersionString"] isEqual:@"0.2.3"]) return 2;
        Driver *driver=[Driver new];
        SPUUpdater *updater=[[SPUUpdater alloc] initWithHostBundle:app applicationBundle:app userDriver:driver delegate:nil];
        NSError *error=nil;
        if (![updater startUpdater:&error]) { NSLog(@"%@",error);return 3; }
        [updater checkForUpdates];
        [NSApp run];
        (void)updater;
    }
}
