#pragma once

#ifdef OTCLIENT_IOS

#import <UIKit/UIKit.h>

// Full screen view: Metal layer for ANGLE, touches and the system keyboard
@interface OTGameView : UIView <UIKeyInput>
+ (OTGameView*)shared;
- (void)showKeyboardForFieldAt:(CGFloat)bottom; // bottom of the field, in points
- (void)hideKeyboard;
@end

#endif
