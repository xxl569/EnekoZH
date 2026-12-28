//
//  Eneko.m
//  Eneko
//
//  Created by Alexandra (@Traurige)
//  Hardened for iOS 15-17+ roothide stability (thread-safe state machine)
//

#import "Eneko.h"

static BOOL isLockScreenVisible = YES;
static BOOL isHomeScreenVisible = NO;
static BOOL isScreenOn = YES;
static BOOL isInCall = NO;
static BOOL isInApp = NO;
static BOOL isControlCenterVisible = NO;
static BOOL isCameraVisible = NO;
static BOOL isEmergencyCallVisible = NO;
static BOOL isModalVisible = NO;
static BOOL isInLowPowerMode = NO;

static int lastObservedCallState = -1;
static int lastObservedMediaPlaying = -1;

static AVQueuePlayer *lockScreenPlayer = nil;
static AVPlayerItem *lockScreenPlayerItem = nil;
static AVPlayerLooper *lockScreenPlayerLooper = nil;
static AVPlayerLayer *lockScreenPlayerLayer = nil;

static AVQueuePlayer *homeScreenPlayer = nil;
static AVPlayerItem *homeScreenPlayerItem = nil;
static AVPlayerLooper *homeScreenPlayerLooper = nil;
static AVPlayerLayer *homeScreenPlayerLayer = nil;

static NSUserDefaults *preferences = nil;
static BOOL pfEnabled = YES;
static BOOL pfEnableLockScreenWallpaper = NO;
static CGFloat pfLockScreenVolume = 0;
static BOOL pfEnableHomeScreenWallpaper = NO;
static CGFloat pfHomeScreenVolume = 0;
static BOOL pfZoomWallpaper = YES;
static BOOL pfMuteWhenMusicPlays = YES;
static BOOL pfDisableInLowPowerMode = YES;

static inline void eneko_run_on_main(dispatch_block_t block) {
	if (!block) return;
	if ([NSThread isMainThread]) {
		block();
	} else {
		dispatch_async(dispatch_get_main_queue(), block);
	}
}

static BOOL eneko_isValidVideoURL(NSURL *url) {
	if (!url || ![url isFileURL] || url.path.length == 0) {
		return NO;
	}
	BOOL isDir = NO;
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm fileExistsAtPath:url.path isDirectory:&isDir] || isDir) {
		return NO;
	}
	NSDictionary *attrs = [fm attributesOfItemAtPath:url.path error:nil];
	return [attrs fileSize] > 0;
}

static void eneko_releasePlayer(AVQueuePlayer * __strong *playerPtr,
	AVPlayerItem * __strong *itemPtr,
	AVPlayerLooper * __strong *looperPtr,
	AVPlayerLayer * __strong *layerPtr) {
	if (looperPtr && *looperPtr) {
		[*looperPtr disableLooping];
		*looperPtr = nil;
	}
	if (playerPtr && *playerPtr) {
		[*playerPtr pause];
		[*playerPtr removeAllItems];
		*playerPtr = nil;
	}
	if (itemPtr && *itemPtr) {
		*itemPtr = nil;
	}
	if (layerPtr && *layerPtr) {
		[*layerPtr removeFromSuperlayer];
		*layerPtr = nil;
	}
}

static void eneko_syncPlaybackState(void) {
	eneko_run_on_main(^{
		BOOL hideForLPM = (pfDisableInLowPowerMode && isInLowPowerMode);
		if (lockScreenPlayerLayer) {
			[lockScreenPlayerLayer setHidden:hideForLPM];
		}
		if (homeScreenPlayerLayer) {
			[homeScreenPlayerLayer setHidden:hideForLPM];
		}

		BOOL blocked = (!pfEnabled || !isScreenOn || isInCall || isInApp ||
			isControlCenterVisible || isCameraVisible ||
			isEmergencyCallVisible || isModalVisible || hideForLPM);
		if (blocked) {
			if (lockScreenPlayer) [lockScreenPlayer pause];
			if (homeScreenPlayer) [homeScreenPlayer pause];
			return;
		}

		if (isLockScreenVisible) {
			if (homeScreenPlayer) [homeScreenPlayer pause];
			if (lockScreenPlayer) [lockScreenPlayer play];
		} else if (isHomeScreenVisible) {
			if (lockScreenPlayer) [lockScreenPlayer pause];
			if (homeScreenPlayer) [homeScreenPlayer play];
		} else {
			if (lockScreenPlayer) [lockScreenPlayer pause];
			if (homeScreenPlayer) [homeScreenPlayer pause];
		}
	});
}

static void eneko_setupPlayerInView(UIView *view,
	NSString *prefKey,
	CGFloat volume,
	BOOL zoom,
	AVQueuePlayer * __strong *playerPtr,
	AVPlayerItem * __strong *itemPtr,
	AVPlayerLooper * __strong *looperPtr,
	AVPlayerLayer * __strong *layerPtr) {
	if (!view) return;

	eneko_releasePlayer(playerPtr, itemPtr, looperPtr, layerPtr);

	NSURL *url = [GcImagePickerUtils videoURLFromDefaults:kPreferencesIdentifier
												  withKey:prefKey];
	if (!eneko_isValidVideoURL(url)) {
		return;
	}

	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	AVQueuePlayer *player = [AVQueuePlayer playerWithPlayerItem:item];
	if (!item || !player) {
		return;
	}

	[player setPreventsDisplaySleepDuringVideoPlayback:NO];
	[player setAllowsExternalPlayback:NO];

	if (volume <= 0.001f) {
		[player setMuted:YES];
		[player setVolume:0.0f];
	} else {
		[player setMuted:NO];
		[player setVolume:volume];
		[[AVAudioSession sharedInstance]
			setCategory:AVAudioSessionCategoryAmbient
			withOptions:AVAudioSessionCategoryOptionMixWithOthers
				  error:nil];
	}

	AVPlayerLooper *looper =
		[AVPlayerLooper playerLooperWithPlayer:player templateItem:item];

	AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:player];
	[layer setVideoGravity:AVLayerVideoGravityResizeAspectFill];
	[layer setFrame:[[view layer] bounds]];
	if (zoom) {
		[layer setTransform:CATransform3DMakeScale(1.15, 1.15, 2)];
	}
	[layer setHidden:(pfDisableInLowPowerMode && isInLowPowerMode)];
	[[view layer] insertSublayer:layer atIndex:0];

	*itemPtr = item;
	*playerPtr = player;
	*looperPtr = looper;
	*layerPtr = layer;

	eneko_syncPlaybackState();
}

#pragma mark - Lock screen class hooks

static void (*orig_CSCoverSheetViewController_viewDidLoad)(
	CSCoverSheetViewController *self,
	SEL _cmd);
static void override_CSCoverSheetViewController_viewDidLoad(
	CSCoverSheetViewController *self,
	SEL _cmd) {
	orig_CSCoverSheetViewController_viewDidLoad(self, _cmd);

	eneko_setupPlayerInView([self view],
		kPreferenceKeyLockScreenWallpaper,
		pfLockScreenVolume,
		NO,
		&lockScreenPlayer,
		&lockScreenPlayerItem,
		&lockScreenPlayerLooper,
		&lockScreenPlayerLayer);

	[[NSNotificationCenter defaultCenter] removeObserver:self
													name:@"enekoScreenRotated"
												  object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(adjustFrame)
												 name:@"enekoScreenRotated"
											   object:nil];
}

static void CSCoverSheetViewController_adjustFrame(
	CSCoverSheetViewController *self,
	SEL _cmd) {
	if (!lockScreenPlayerLayer || ![self isViewLoaded]) return;
	[lockScreenPlayerLayer setFrame:[[[self view] layer] bounds]];
}

#pragma mark - Home screen class hooks

static void (*orig_SBIconController_viewDidLoad)(SBIconController *self,
	SEL _cmd);
static void override_SBIconController_viewDidLoad(SBIconController *self,
	SEL _cmd) {
	orig_SBIconController_viewDidLoad(self, _cmd);

	eneko_setupPlayerInView([self view],
		kPreferenceKeyHomeScreenWallpaper,
		pfHomeScreenVolume,
		pfZoomWallpaper,
		&homeScreenPlayer,
		&homeScreenPlayerItem,
		&homeScreenPlayerLooper,
		&homeScreenPlayerLayer);

	[[NSNotificationCenter defaultCenter] removeObserver:self
													name:@"enekoScreenRotated"
												  object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(adjustFrame)
												 name:@"enekoScreenRotated"
											   object:nil];
}

static void SBIconController_adjustFrame(SBIconController *self, SEL _cmd) {
	if (!homeScreenPlayerLayer || ![self isViewLoaded]) return;
	[homeScreenPlayerLayer setFrame:[[[self view] layer] bounds]];
}

static void (*orig_SBHomeScreenViewController_viewDidLoad)(
	SBHomeScreenViewController *self,
	SEL _cmd);
static void override_SBHomeScreenViewController_viewDidLoad(
	SBHomeScreenViewController *self,
	SEL _cmd) {
	orig_SBHomeScreenViewController_viewDidLoad(self, _cmd);

	eneko_setupPlayerInView([self view],
		kPreferenceKeyHomeScreenWallpaper,
		pfHomeScreenVolume,
		pfZoomWallpaper,
		&homeScreenPlayer,
		&homeScreenPlayerItem,
		&homeScreenPlayerLooper,
		&homeScreenPlayerLayer);

	[[NSNotificationCenter defaultCenter] removeObserver:self
													name:@"enekoScreenRotated"
												  object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(adjustFrame)
												 name:@"enekoScreenRotated"
											   object:nil];
}

static void SBHomeScreenViewController_adjustFrame(
	SBHomeScreenViewController *self,
	SEL _cmd) {
	if (!homeScreenPlayerLayer || ![self isViewLoaded]) return;
	[homeScreenPlayerLayer setFrame:[[[self view] layer] bounds]];
}

#pragma mark - Management class hooks

static void (*orig_CSCoverSheetViewController_viewWillAppear)(
	CSCoverSheetViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_CSCoverSheetViewController_viewWillAppear(
	CSCoverSheetViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_CSCoverSheetViewController_viewWillAppear(self, _cmd, animated);

	isLockScreenVisible = YES;
	if (lockScreenPlayerLayer && [self respondsToSelector:@selector(adjustFrame)]) {
		[self adjustFrame];
	}
	eneko_syncPlaybackState();
}

static void (*orig_CSCoverSheetViewController_viewWillDisappear)(
	CSCoverSheetViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_CSCoverSheetViewController_viewWillDisappear(
	CSCoverSheetViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_CSCoverSheetViewController_viewWillDisappear(self, _cmd, animated);

	isLockScreenVisible = NO;
	eneko_syncPlaybackState();
}

static void (*orig_SBIconController_viewWillAppear)(SBIconController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBIconController_viewWillAppear(SBIconController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBIconController_viewWillAppear(self, _cmd, animated);

	isHomeScreenVisible = YES;
	if (homeScreenPlayerLayer && [self respondsToSelector:@selector(adjustFrame)]) {
		[self adjustFrame];
	}
	eneko_syncPlaybackState();
}

static void (*orig_SBHomeScreenViewController_viewWillAppear)(
	SBHomeScreenViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBHomeScreenViewController_viewWillAppear(
	SBHomeScreenViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBHomeScreenViewController_viewWillAppear(self, _cmd, animated);

	isHomeScreenVisible = YES;
	if (homeScreenPlayerLayer && [self respondsToSelector:@selector(adjustFrame)]) {
		[self adjustFrame];
	}
	eneko_syncPlaybackState();
}

static void (*orig_SBIconController_viewWillDisappear)(SBIconController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBIconController_viewWillDisappear(SBIconController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBIconController_viewWillDisappear(self, _cmd, animated);

	isHomeScreenVisible = NO;
	eneko_syncPlaybackState();
}

static void (*orig_SBHomeScreenViewController_viewWillDisappear)(
	SBHomeScreenViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBHomeScreenViewController_viewWillDisappear(
	SBHomeScreenViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBHomeScreenViewController_viewWillDisappear(self, _cmd, animated);

	isHomeScreenVisible = NO;
	eneko_syncPlaybackState();
}

static void (*orig_CCUIModularControlCenterOverlayViewController_viewWillAppear)(
	CCUIModularControlCenterOverlayViewController *self,
	SEL _cmd,
	BOOL animated);
static void
	override_CCUIModularControlCenterOverlayViewController_viewWillAppear(
		CCUIModularControlCenterOverlayViewController *self,
		SEL _cmd,
		BOOL animated) {
	orig_CCUIModularControlCenterOverlayViewController_viewWillAppear(self, _cmd,
		animated);

	isControlCenterVisible = YES;
	eneko_syncPlaybackState();
}

static void (
	*orig_CCUIModularControlCenterOverlayViewController_viewWillDisappear)(
	CCUIModularControlCenterOverlayViewController *self,
	SEL _cmd,
	BOOL animated);
static void
	override_CCUIModularControlCenterOverlayViewController_viewWillDisappear(
		CCUIModularControlCenterOverlayViewController *self,
		SEL _cmd,
		BOOL animated) {
	orig_CCUIModularControlCenterOverlayViewController_viewWillDisappear(
		self, _cmd, animated);

	isControlCenterVisible = NO;
	eneko_syncPlaybackState();
}

static void (*orig_SBBacklightController_turnOnScreenFullyWithBacklightSource)(
	SBBacklightController *self,
	SEL _cmd,
	int source);
static void override_SBBacklightController_turnOnScreenFullyWithBacklightSource(
	SBBacklightController *self,
	SEL _cmd,
	int source) {
	orig_SBBacklightController_turnOnScreenFullyWithBacklightSource(self, _cmd,
		source);

	if (isScreenOn) {
		return;
	}
	isScreenOn = YES;
	eneko_syncPlaybackState();
}

static void (*orig_SBLockScreenManager_lockUIFromSource_withOptions)(
	SBLockScreenManager *self,
	SEL _cmd,
	int source,
	id options);
static void override_SBLockScreenManager_lockUIFromSource_withOptions(
	SBLockScreenManager *self,
	SEL _cmd,
	int source,
	id options) {
	orig_SBLockScreenManager_lockUIFromSource_withOptions(self, _cmd, source,
		options);

	isScreenOn = NO;
	eneko_syncPlaybackState();
}

static void (*orig_SpringBoard_frontDisplayDidChange)(SpringBoard *self,
	SEL _cmd,
	id newDisplay);
static void override_SpringBoard_frontDisplayDidChange(SpringBoard *self,
	SEL _cmd,
	id newDisplay) {
	orig_SpringBoard_frontDisplayDidChange(self, _cmd, newDisplay);

	BOOL nowInApp = (newDisplay != nil);
	if (nowInApp != isInApp) {
		isInApp = nowInApp;
		eneko_syncPlaybackState();
	}
}

static void (
	*orig_SpringBoard_noteInterfaceOrientationChanged_duration_logMessage)(
	SpringBoard *self,
	SEL _cmd,
	long long orientation,
	double duration,
	NSString *logMessage);
static void
	override_SpringBoard_noteInterfaceOrientationChanged_duration_logMessage(
		SpringBoard *self,
		SEL _cmd,
		long long orientation,
		double duration,
		NSString *logMessage) {
	orig_SpringBoard_noteInterfaceOrientationChanged_duration_logMessage(
		self, _cmd, orientation, duration, logMessage);

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			[[NSNotificationCenter defaultCenter]
				postNotificationName:@"enekoScreenRotated"
							  object:nil];
		});
}

static BOOL (*orig_SBMediaController_isPlaying)(SBMediaController *self,
	SEL _cmd);
static BOOL override_SBMediaController_isPlaying(SBMediaController *self,
	SEL _cmd) {
	BOOL orig = orig_SBMediaController_isPlaying(self, _cmd);

	if (!pfMuteWhenMusicPlays ||
		(pfLockScreenVolume <= 0.001f && pfHomeScreenVolume <= 0.001f)) {
		return orig;
	}

	int state = orig ? 1 : 0;
	if (state == lastObservedMediaPlaying) {
		return orig;
	}
	lastObservedMediaPlaying = state;

	eneko_run_on_main(^{
		if (orig) {
			if (lockScreenPlayer && ![lockScreenPlayer isMuted]) {
				[lockScreenPlayer setVolume:0.0f];
			}
			if (homeScreenPlayer && ![homeScreenPlayer isMuted]) {
				[homeScreenPlayer setVolume:0.0f];
			}
		} else {
			if (lockScreenPlayer && ![lockScreenPlayer isMuted]) {
				[lockScreenPlayer setVolume:pfLockScreenVolume];
			}
			if (homeScreenPlayer && ![homeScreenPlayer isMuted]) {
				[homeScreenPlayer setVolume:pfHomeScreenVolume];
			}
		}
	});

	return orig;
}

static int (*orig_TUCall_status)(TUCall *self, SEL _cmd);
static int override_TUCall_status(TUCall *self, SEL _cmd) {
	int orig = orig_TUCall_status(self, _cmd);
	int nowInCall = (orig != 6) ? 1 : 0;
	if (nowInCall == lastObservedCallState) {
		return orig;
	}
	lastObservedCallState = nowInCall;

	eneko_run_on_main(^{
		isInCall = (nowInCall == 1);
		eneko_syncPlaybackState();
	});

	return orig;
}

static void (*orig_SiriUIBackgroundBlurView_removeFromSuperview)(
	SiriUIBackgroundBlurView *self,
	SEL _cmd);
static void override_SiriUIBackgroundBlurView_removeFromSuperview(
	SiriUIBackgroundBlurView *self,
	SEL _cmd) {
	orig_SiriUIBackgroundBlurView_removeFromSuperview(self, _cmd);
	eneko_syncPlaybackState();
}

static void (*orig_SBDashBoardCameraPageViewController_viewWillAppear)(
	SBDashBoardCameraPageViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBDashBoardCameraPageViewController_viewWillAppear(
	SBDashBoardCameraPageViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBDashBoardCameraPageViewController_viewWillAppear(self, _cmd, animated);

	isCameraVisible = YES;
	eneko_syncPlaybackState();
}

static void (*orig_SBDashBoardCameraPageViewController_viewWillDisappear)(
	SBDashBoardCameraPageViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBDashBoardCameraPageViewController_viewWillDisappear(
	SBDashBoardCameraPageViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBDashBoardCameraPageViewController_viewWillDisappear(self, _cmd,
		animated);

	isCameraVisible = NO;
	eneko_syncPlaybackState();
}

static void (*orig_CSModalButton_didMoveToWindow)(CSModalButton *self,
	SEL _cmd);
static void override_CSModalButton_didMoveToWindow(CSModalButton *self,
	SEL _cmd) {
	orig_CSModalButton_didMoveToWindow(self, _cmd);

	BOOL attached = ([self window] != nil);
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			isModalVisible = attached;
			eneko_syncPlaybackState();
		});
}

static void (*orig_CSModalButton_removeFromSuperview)(CSModalButton *self,
	SEL _cmd);
static void override_CSModalButton_removeFromSuperview(CSModalButton *self,
	SEL _cmd) {
	orig_CSModalButton_removeFromSuperview(self, _cmd);

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			isModalVisible = NO;
			eneko_syncPlaybackState();
		});
}

static void (*orig_SBLockScreenEmergencyCallViewController_viewWillAppear)(
	SBLockScreenEmergencyCallViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBLockScreenEmergencyCallViewController_viewWillAppear(
	SBLockScreenEmergencyCallViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBLockScreenEmergencyCallViewController_viewWillAppear(self, _cmd,
		animated);

	isEmergencyCallVisible = YES;
	eneko_syncPlaybackState();
}

static void (*orig_SBLockScreenEmergencyCallViewController_viewWillDisappear)(
	SBLockScreenEmergencyCallViewController *self,
	SEL _cmd,
	BOOL animated);
static void override_SBLockScreenEmergencyCallViewController_viewWillDisappear(
	SBLockScreenEmergencyCallViewController *self,
	SEL _cmd,
	BOOL animated) {
	orig_SBLockScreenEmergencyCallViewController_viewWillDisappear(self, _cmd,
		animated);

	isEmergencyCallVisible = NO;
	eneko_syncPlaybackState();
}

#pragma mark - Preferences

static void load_preferences(void) {
	preferences =
		[[NSUserDefaults alloc] initWithSuiteName:kPreferencesIdentifier];

	[preferences registerDefaults:@{
		kPreferenceKeyEnabled: @(kPreferenceKeyEnabledDefaultValue),
		kPreferenceKeyEnableLockScreenWallpaper:
			@(kPreferenceKeyEnableLockScreenWallpaperDefaultValue),
		kPreferenceKeyLockScreenVolume:
			@(kPreferenceKeyLockScreenVolumeDefaultValue),
		kPreferenceKeyEnableHomeScreenWallpaper:
			@(kPreferenceKeyEnableHomeScreenWallpaperDefaultValue),
		kPreferenceKeyHomeScreenVolume:
			@(kPreferenceKeyHomeScreenVolumeDefaultValue),
		kPreferenceKeyZoomWallpaper: @(kPreferenceKeyZoomWallpaperDefaultValue),
		kPreferenceKeyMuteWhenMusicPlays:
			@(kPreferenceKeyMuteWhenMusicPlaysDefaultValue),
		kPreferenceKeyDisableInLowPowerMode:
			@(kPreferenceKeyDisableInLowPowerModeDefaultValue)
	}];

	pfEnabled = [[preferences objectForKey:kPreferenceKeyEnabled] boolValue];
	pfEnableLockScreenWallpaper = [[preferences
		objectForKey:kPreferenceKeyEnableLockScreenWallpaper] boolValue];
	pfLockScreenVolume =
		[[preferences objectForKey:kPreferenceKeyLockScreenVolume] floatValue];
	pfEnableHomeScreenWallpaper = [[preferences
		objectForKey:kPreferenceKeyEnableHomeScreenWallpaper] boolValue];
	pfHomeScreenVolume =
		[[preferences objectForKey:kPreferenceKeyHomeScreenVolume] floatValue];
	pfZoomWallpaper =
		[[preferences objectForKey:kPreferenceKeyZoomWallpaper] boolValue];
	pfMuteWhenMusicPlays =
		[[preferences objectForKey:kPreferenceKeyMuteWhenMusicPlays] boolValue];
	pfDisableInLowPowerMode = [[preferences
		objectForKey:kPreferenceKeyDisableInLowPowerMode] boolValue];
}

static void preferences_reload_callback(CFNotificationCenterRef center,
	void *observer,
	CFStringRef name,
	const void *object,
	CFDictionaryRef userInfo) {
	eneko_run_on_main(^{
		load_preferences();
		eneko_syncPlaybackState();
	});
}

static void safe_hook(const char *className,
	SEL selector,
	IMP replacement,
	IMP *original) {
	Class cls = objc_getClass(className);
	if (cls) {
		MSHookMessageEx(cls, selector, replacement, original);
	}
}

__attribute((constructor)) static void initialize(void) {
	load_preferences();

	if (!pfEnabled) {
		return;
	}

	isInLowPowerMode = [[NSProcessInfo processInfo] isLowPowerModeEnabled];

	// 使用官方电源状态通知替代高危 NSProcessInfo Hook，零多线程竞态。
	[[NSNotificationCenter defaultCenter]
		addObserverForName:NSProcessInfoPowerStateDidChangeNotification
					object:nil
					 queue:[NSOperationQueue mainQueue]
				usingBlock:^(NSNotification *note) {
					isInLowPowerMode =
						[[NSProcessInfo processInfo] isLowPowerModeEnabled];
					eneko_syncPlaybackState();
				}];

	// 内核级息屏状态通知，确保自动息屏时 100% 暂停视频释放硬件解码器。
	static int blankToken = 0;
	notify_register_dispatch("com.apple.springboard.hasBlankedScreen",
		&blankToken,
		dispatch_get_main_queue(),
		^(int token) {
			uint64_t state = 0;
			notify_get_state(token, &state);
			isScreenOn = (state == 0);
			eneko_syncPlaybackState();
		});

	if (pfEnableLockScreenWallpaper) {
		Class lsCls = objc_getClass("CSCoverSheetViewController");
		if (lsCls) {
			class_addMethod(lsCls,
				@selector(adjustFrame),
				(IMP)&CSCoverSheetViewController_adjustFrame, "v@:");
			MSHookMessageEx(lsCls,
				@selector(viewDidLoad),
				(IMP)&override_CSCoverSheetViewController_viewDidLoad,
				(IMP *)&orig_CSCoverSheetViewController_viewDidLoad);
		}
	}

	if (pfEnableHomeScreenWallpaper) {
		if ([[NSProcessInfo processInfo] operatingSystemVersion].majorVersion >= 17) {
			Class hs17Cls = objc_getClass("SBHomeScreenViewController");
			if (hs17Cls) {
				class_addMethod(hs17Cls, @selector(adjustFrame),
					(IMP)&SBHomeScreenViewController_adjustFrame, "v@:");
				MSHookMessageEx(hs17Cls, @selector(viewDidLoad),
					(IMP)&override_SBHomeScreenViewController_viewDidLoad,
					(IMP *)&orig_SBHomeScreenViewController_viewDidLoad);
			}
		} else {
			Class iconCls = objc_getClass("SBIconController");
			if (iconCls) {
				class_addMethod(iconCls, @selector(adjustFrame),
					(IMP)&SBIconController_adjustFrame, "v@:");
				MSHookMessageEx(iconCls, @selector(viewDidLoad),
					(IMP)&override_SBIconController_viewDidLoad,
					(IMP *)&orig_SBIconController_viewDidLoad);
			}
		}
	}

	safe_hook("CSCoverSheetViewController",
		@selector(viewWillAppear:),
		(IMP)&override_CSCoverSheetViewController_viewWillAppear,
		(IMP *)&orig_CSCoverSheetViewController_viewWillAppear);
	safe_hook("CSCoverSheetViewController",
		@selector(viewWillDisappear:),
		(IMP)&override_CSCoverSheetViewController_viewWillDisappear,
		(IMP *)&orig_CSCoverSheetViewController_viewWillDisappear);
	if ([[NSProcessInfo processInfo] operatingSystemVersion].majorVersion >= 17) {
		safe_hook("SBHomeScreenViewController", @selector(viewWillAppear:),
			(IMP)&override_SBHomeScreenViewController_viewWillAppear,
			(IMP *)&orig_SBHomeScreenViewController_viewWillAppear);
		safe_hook("SBHomeScreenViewController", @selector(viewWillDisappear:),
			(IMP)&override_SBHomeScreenViewController_viewWillDisappear,
			(IMP *)&orig_SBHomeScreenViewController_viewWillDisappear);
	} else {
		safe_hook("SBIconController", @selector(viewWillAppear:),
			(IMP)&override_SBIconController_viewWillAppear,
			(IMP *)&orig_SBIconController_viewWillAppear);
		safe_hook("SBIconController", @selector(viewWillDisappear:),
			(IMP)&override_SBIconController_viewWillDisappear,
			(IMP *)&orig_SBIconController_viewWillDisappear);
	}
	safe_hook("CCUIModularControlCenterOverlayViewController",
		@selector(viewWillAppear:),
		(IMP)&override_CCUIModularControlCenterOverlayViewController_viewWillAppear,
		(IMP *)&orig_CCUIModularControlCenterOverlayViewController_viewWillAppear);
	safe_hook("CCUIModularControlCenterOverlayViewController",
		@selector(viewWillDisappear:),
		(IMP)&override_CCUIModularControlCenterOverlayViewController_viewWillDisappear,
		(IMP *)&orig_CCUIModularControlCenterOverlayViewController_viewWillDisappear);
	safe_hook("SBBacklightController",
		@selector(turnOnScreenFullyWithBacklightSource:),
		(IMP)&override_SBBacklightController_turnOnScreenFullyWithBacklightSource,
		(IMP *)&orig_SBBacklightController_turnOnScreenFullyWithBacklightSource);
	safe_hook("SBLockScreenManager",
		@selector(lockUIFromSource:withOptions:),
		(IMP)&override_SBLockScreenManager_lockUIFromSource_withOptions,
		(IMP *)&orig_SBLockScreenManager_lockUIFromSource_withOptions);
	safe_hook("SpringBoard",
		@selector(frontDisplayDidChange:),
		(IMP)&override_SpringBoard_frontDisplayDidChange,
		(IMP *)&orig_SpringBoard_frontDisplayDidChange);
	safe_hook("SpringBoard",
		@selector(noteInterfaceOrientationChanged:duration:logMessage:),
		(IMP)&override_SpringBoard_noteInterfaceOrientationChanged_duration_logMessage,
		(IMP *)&orig_SpringBoard_noteInterfaceOrientationChanged_duration_logMessage);
	safe_hook("SBMediaController", @selector(isPlaying),
		(IMP)&override_SBMediaController_isPlaying,
		(IMP *)&orig_SBMediaController_isPlaying);
	safe_hook("TUCall", @selector(status),
		(IMP)&override_TUCall_status, (IMP *)&orig_TUCall_status);
	safe_hook("SiriUIBackgroundBlurView",
		@selector(removeFromSuperview),
		(IMP)&override_SiriUIBackgroundBlurView_removeFromSuperview,
		(IMP *)&orig_SiriUIBackgroundBlurView_removeFromSuperview);
	safe_hook("SBDashBoardCameraPageViewController",
		@selector(viewWillAppear:),
		(IMP)&override_SBDashBoardCameraPageViewController_viewWillAppear,
		(IMP *)&orig_SBDashBoardCameraPageViewController_viewWillAppear);
	safe_hook("SBDashBoardCameraPageViewController",
		@selector(viewWillDisappear:),
		(IMP)&override_SBDashBoardCameraPageViewController_viewWillDisappear,
		(IMP *)&orig_SBDashBoardCameraPageViewController_viewWillDisappear);
	safe_hook("CSModalButton", @selector(didMoveToWindow),
		(IMP)&override_CSModalButton_didMoveToWindow,
		(IMP *)&orig_CSModalButton_didMoveToWindow);
	safe_hook("CSModalButton",
		@selector(removeFromSuperview),
		(IMP)&override_CSModalButton_removeFromSuperview,
		(IMP *)&orig_CSModalButton_removeFromSuperview);
	safe_hook("SBLockScreenEmergencyCallViewController",
		@selector(viewWillAppear:),
		(IMP)&override_SBLockScreenEmergencyCallViewController_viewWillAppear,
		(IMP *)&orig_SBLockScreenEmergencyCallViewController_viewWillAppear);
	safe_hook("SBLockScreenEmergencyCallViewController",
		@selector(viewWillDisappear:),
		(IMP)&override_SBLockScreenEmergencyCallViewController_viewWillDisappear,
		(IMP *)&orig_SBLockScreenEmergencyCallViewController_viewWillDisappear);

	CFNotificationCenterAddObserver(
		CFNotificationCenterGetDarwinNotifyCenter(), NULL,
		preferences_reload_callback,
		(CFStringRef)kNotificationKeyPreferencesReload, NULL,
		(CFNotificationSuspensionBehavior)kNilOptions);
}
