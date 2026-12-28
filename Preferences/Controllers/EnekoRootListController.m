#include "EnekoRootListController.h"

@implementation EnekoRootListController
- (NSArray *)specifiers {
	if (!_specifiers) {
		_specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
	}

	return _specifiers;
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
	[super setPreferenceValue:value specifier:specifier];

	if ([[specifier propertyForKey:@"key"] isEqualToString:kPreferenceKeyEnabled] ||
		[[specifier propertyForKey:@"key"] isEqualToString:kPreferenceKeyEnableLockScreenWallpaper] ||
		[[specifier propertyForKey:@"key"] isEqualToString:kPreferenceKeyLockScreenVolume] ||
		[[specifier propertyForKey:@"key"] isEqualToString:kPreferenceKeyEnableHomeScreenWallpaper] ||
		[[specifier propertyForKey:@"key"] isEqualToString:kPreferenceKeyHomeScreenVolume]) {
		[self respringPrompt];
	}
}

- (void)cataloguePrompt {
	UIAlertController *catalogueAlert = [UIAlertController alertControllerWithTitle:@"选择在线壁纸网站" message:nil preferredStyle:UIAlertControllerStyleActionSheet];

	UIAlertAction *myLiveWallpapersAction = [UIAlertAction actionWithTitle:@"MyLiveWallpapers" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		[self openCatalogueWithUrl:[NSURL URLWithString:@"https://mylivewallpapers.com"]];
	}];

	UIAlertAction *liveWallpapers4FreeAction = [UIAlertAction actionWithTitle:@"LiveWallpapers4Free" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		[self openCatalogueWithUrl:[NSURL URLWithString:@"https://livewallpapers4free.com"]];
	}];

	UIAlertAction *liveWallPAction = [UIAlertAction actionWithTitle:@"LiveWallP" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		[self openCatalogueWithUrl:[NSURL URLWithString:@"https://livewallp.com"]];
	}];

	UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];

	[catalogueAlert addAction:myLiveWallpapersAction];
	[catalogueAlert addAction:liveWallpapers4FreeAction];
	[catalogueAlert addAction:liveWallPAction];
	[catalogueAlert addAction:cancelAction];

	[self presentViewController:catalogueAlert animated:YES completion:nil];
}

- (void)openCatalogueWithUrl:(NSURL *)url {
	SFSafariViewController *safariViewController = [[SFSafariViewController alloc] initWithURL:url];
	[safariViewController setDelegate:self];
	[self presentViewController:safariViewController animated:YES completion:nil];
}

- (void)respringPrompt {
	UIAlertController *resetAlert = [UIAlertController alertControllerWithTitle:@"Eneko 动态壁纸" message:@"此项更改需要注销 (Respring) 才能生效，是否立即注销？" preferredStyle:UIAlertControllerStyleAlert];

	UIAlertAction *yesAction = [UIAlertAction actionWithTitle:@"立即注销" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
		[self respring];
	}];

	UIAlertAction *noAction = [UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:nil];

	[resetAlert addAction:yesAction];
	[resetAlert addAction:noAction];

	[self presentViewController:resetAlert animated:YES completion:nil];
}

- (void)respring {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *sbreloadPath = jbroot(@"/usr/bin/sbreload");
	NSString *killallPath = jbroot(@"/usr/bin/killall");
	@try {
		NSTask *task = [[NSTask alloc] init];
		if ([fm isExecutableFileAtPath:sbreloadPath]) {
			[task setLaunchPath:sbreloadPath];
			[task setArguments:@[]];
		} else if ([fm isExecutableFileAtPath:killallPath]) {
			[task setLaunchPath:killallPath];
			[task setArguments:@[@"backboardd"]];
		} else {
			return;
		}
		[task launch];
	} @catch (NSException *exception) {
		NSLog(@"[Eneko] respring failed: %@", exception);
	}
}

- (void)resetPrompt {
	UIAlertController *resetAlert = [UIAlertController alertControllerWithTitle:@"Eneko 动态壁纸" message:@"确定要重置 Eneko 的全部设置并清除已选视频记录吗？" preferredStyle:UIAlertControllerStyleAlert];

	UIAlertAction *yesAction = [UIAlertAction actionWithTitle:@"确定重置" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
		[self resetPreferences];
	}];

	UIAlertAction *noAction = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];

	[resetAlert addAction:yesAction];
	[resetAlert addAction:noAction];

	[self presentViewController:resetAlert animated:YES completion:nil];
}

- (void)resetPreferences {
	NSUserDefaults *userDefaults = [[NSUserDefaults alloc] initWithSuiteName:kPreferencesIdentifier];

	for (NSString *key in [userDefaults dictionaryRepresentation]) {
		[userDefaults removeObjectForKey:key];
	}

	NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@/", kPreferencesIdentifier];
	[[NSFileManager defaultManager] removeItemAtPath:jbroot(path) error:nil];

	[self reloadSpecifiers];
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (CFStringRef)kNotificationKeyPreferencesReload, nil, nil, YES);
}
@end
