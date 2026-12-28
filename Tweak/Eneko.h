//
//  Eneko.h
//  Eneko
//
//  Created by Alexandra (@Traurige)
//

#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <roothide.h>
#import <substrate.h>

#import "../Preferences/NotificationKeys.h"
#import "../Preferences/PreferenceKeys.h"
#import "GcUniversal/GcImagePickerUtils.h"

@interface CSCoverSheetViewController : UIViewController
- (void)adjustFrame;
@end

@interface SBIconController : UIViewController
- (void)adjustFrame;
@end

@interface SBHomeScreenViewController : UIViewController
- (void)adjustFrame;
@end

@interface CCUIModularControlCenterOverlayViewController : UIViewController
@end

@interface SBBacklightController : NSObject
@end

@interface SBLockScreenManager : NSObject
@end

@interface SpringBoard : UIApplication
@end

@interface SBMediaController : NSObject
@end

@interface TUCall : NSObject
@end

@interface SiriUIBackgroundBlurView : UIView
@end

@interface SBDashBoardCameraPageViewController : UIViewController
@end

@interface CSModalButton : UIButton
@end

@interface SBLockScreenEmergencyCallViewController : UIViewController
@end
