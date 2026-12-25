/*
 * iOS entry point. UIKit takes the main thread; the regular main() (compiled as otclient_main) runs on a thread of its own.
 */
#ifdef OTCLIENT_IOS

#include <framework/platform/ioswindow.h>

#define Point MacPoint
#define Size MacSize
#define Rect MacRect
#import <AVFAudio/AVFAudio.h>
#import <QuartzCore/CAMetalLayer.h>
#undef Point
#undef Size
#undef Rect

#import <framework/platform/iosview.h>
#include <framework/sound/soundmanager.h>

extern int otclient_main(int argc, const char* argv[]);

static OTGameView* s_view = nil;

@implementation OTGameView {
    NSMutableArray* _fingers;
    CGFloat _fieldBottom;
    CGFloat _keyboardTop;
}

+ (Class)layerClass { return CAMetalLayer.class; }
+ (OTGameView*)shared { return s_view; }

- (instancetype)initWithFrame:(CGRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        s_view = self;
        _fingers = [NSMutableArray array];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:)
                                                   name:UIKeyboardWillChangeFrameNotification object:nil];
        self.multipleTouchEnabled = YES;
        self.backgroundColor = UIColor.blackColor;
    }
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGFloat scale = self.window.screen.nativeScale ?: UIScreen.mainScreen.nativeScale;
    self.contentScaleFactor = scale;
    const CGSize size = CGSizeMake(self.bounds.size.width * scale, self.bounds.size.height * scale);
    ((CAMetalLayer*)self.layer).drawableSize = size;
    g_iosWindow.surfaceResized((int)size.width, (int)size.height, (float)scale);
}

- (void)push:(IosWindow::EventType)type touches:(NSSet<UITouch*>*)touches
{
    const CGFloat scale = self.contentScaleFactor;
    for (UITouch* touch in touches) {
        // UIKit keeps the same object for a finger until it is lifted: its slot is the finger number
        NSUInteger finger = [_fingers indexOfObjectIdenticalTo:touch];
        if (finger == NSNotFound) {
            if (type != IosWindow::EventType::TouchDown)
                continue;
            finger = [_fingers indexOfObjectIdenticalTo:NSNull.null];
            if (finger == NSNotFound) {
                finger = _fingers.count;
                [_fingers addObject:touch];
            } else {
                _fingers[finger] = touch;
            }
        }
        const CGPoint p = [touch locationInView:self];
        g_iosWindow.pushEvent({ type, ::Point((int)(p.x * scale), (int)(p.y * scale)), {}, Fw::KeyUnknown, (int)finger });
        if (type == IosWindow::EventType::TouchUp || type == IosWindow::EventType::TouchCancel)
            _fingers[finger] = NSNull.null;
    }
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self push:IosWindow::EventType::TouchDown touches:touches]; }
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self push:IosWindow::EventType::TouchMove touches:touches]; }
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self push:IosWindow::EventType::TouchUp touches:touches]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self push:IosWindow::EventType::TouchCancel touches:touches]; }

// keyboard
- (BOOL)canBecomeFirstResponder { return YES; }
- (BOOL)hasText { return YES; }
- (UITextAutocorrectionType)autocorrectionType { return UITextAutocorrectionTypeNo; }
- (UITextAutocapitalizationType)autocapitalizationType { return UITextAutocapitalizationTypeNone; }
- (UITextSpellCheckingType)spellCheckingType { return UITextSpellCheckingTypeNo; }
- (void)showKeyboardForFieldAt:(CGFloat)bottom
{
    _fieldBottom = bottom;
    [self becomeFirstResponder];
    [self liftAboveKeyboard];
}
- (void)hideKeyboard { [self resignFirstResponder]; }

- (void)keyboardChanged:(NSNotification*)note
{
    const CGRect frame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    // from the screen to this view, which starts below the camera cutout; center ignores the lift
    _keyboardTop = frame.origin.y - (self.center.y - self.bounds.size.height / 2);
    [self liftAboveKeyboard];
}

// slides the game up while the keyboard would cover the focused field; touches follow the view
- (void)liftAboveKeyboard
{
    const CGFloat height = self.bounds.size.height;
    CGFloat lift = 0;
    if (self.isFirstResponder && _keyboardTop > 0 && _keyboardTop < height)
        lift = MIN(MAX(_fieldBottom + 12 - _keyboardTop, 0), height - _keyboardTop);
    self.transform = CGAffineTransformMakeTranslation(0, -lift);
}

- (void)key:(Fw::Key)key
{
    g_iosWindow.pushEvent({ IosWindow::EventType::KeyDown, {}, {}, key });
    g_iosWindow.pushEvent({ IosWindow::EventType::KeyUp, {}, {}, key });
}

- (void)insertText:(NSString*)text
{
    if ([text isEqualToString:@"\n"]) {
        [self key:Fw::KeyEnter];
        [self hideKeyboard];
        return;
    }
    // the client speaks Latin-1
    NSData* data = [text dataUsingEncoding:NSISOLatin1StringEncoding allowLossyConversion:YES];
    if (data.length > 0)
        g_iosWindow.pushEvent({ IosWindow::EventType::Text, {}, std::string((const char*)data.bytes, data.length) });
}

- (void)deleteBackward { [self key:Fw::KeyBackspace]; }
@end

@interface OTViewController : UIViewController
@end

@implementation OTViewController
{
    OTGameView* _game;
}
- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    _game = [[OTGameView alloc] initWithFrame:self.view.bounds];
    [self.view addSubview:_game];
}
// the game stays clear of the camera cutout and of the home bar; bounds and center, because the keyboard lift is a transform
- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    const CGRect area = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    _game.bounds = CGRectMake(0, 0, area.size.width, area.size.height);
    _game.center = CGPointMake(CGRectGetMidX(area), CGRectGetMidY(area));
    [_game layoutIfNeeded];
}
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return UIRectEdgeAll; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

// The bundle is read-only and the client writes to its folder (downloaded images, settings): a new version copies the
// game over the previous one, keeping whatever the player already downloaded.
static void installGameData()
{
    NSFileManager* files = NSFileManager.defaultManager;
    NSString* source = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"game_data"];
    NSString* target = [@(iosBaseDir().c_str()) stringByAppendingPathComponent:@"game_data"];
    NSString* marker = [target stringByAppendingPathComponent:@".data.version"];
    NSString* version = [NSString stringWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"data" ofType:@"version"]
                                                  encoding:NSUTF8StringEncoding error:nil];
    NSString* installed = [NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil];
    if (installed && [installed isEqualToString:version])
        return;

    for (NSString* path in [files enumeratorAtPath:source]) {
        NSString* from = [source stringByAppendingPathComponent:path];
        NSString* to = [target stringByAppendingPathComponent:path];
        BOOL folder = NO;
        [files fileExistsAtPath:from isDirectory:&folder];
        if (folder) {
            [files createDirectoryAtPath:to withIntermediateDirectories:YES attributes:nil error:nil];
        } else {
            [files createDirectoryAtPath:to.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            [files removeItemAtPath:to error:nil];
            NSError* error = nil;
            if (![files copyItemAtPath:from toPath:to error:&error]) {
                NSLog(@"GDMOT: could not install %@: %@", path, error);
                return; // no marker: tries again on the next launch
            }
        }
    }
    [version writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

@interface OTAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow* window;
@end

@implementation OTAppDelegate

- (BOOL)application:(UIApplication*)application didFinishLaunchingWithOptions:(NSDictionary*)options
{
    // respects the silent switch and mixes with the player's music
    [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryAmbient error:nil];
    application.idleTimerDisabled = YES;

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [OTViewController new];
    [self.window makeKeyAndVisible];
    [self.window layoutIfNeeded];

    OTGameView* view = OTGameView.shared;
    const CGFloat scale = view.contentScaleFactor;
    g_iosWindow.attachLayer((__bridge void*)view.layer, (int)(view.bounds.size.width * scale), (int)(view.bounds.size.height * scale), (float)scale);

    NSThread* game = [[NSThread alloc] initWithBlock:^{
        installGameData();
        const std::string binary = NSBundle.mainBundle.executablePath.UTF8String;
        const char* args[] = { binary.c_str() };
        otclient_main(1, args);
        exit(0);
    }];
    game.name = @"otclient";
    game.stackSize = 8 * 1024 * 1024; // secondary threads get 512 KB, too little for the engine
    game.qualityOfService = NSQualityOfServiceUserInteractive;
    [game start];
    return YES;
}

- (void)applicationWillResignActive:(UIApplication*)application { g_iosWindow.setActive(false); }
- (void)applicationDidBecomeActive:(UIApplication*)application { g_iosWindow.setActive(true); }
@end

int main(int argc, char* argv[])
{
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(OTAppDelegate.class));
    }
}

#endif
