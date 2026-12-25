#ifdef OTCLIENT_IOS

#include "ioswindow.h"

#include <framework/core/clock.h>

#define EGL_EGL_PROTOTYPES 1
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <EGL/eglext_angle.h>

// UIKit drags in the old MacTypes names, which clash with ours
#define Point MacPoint
#define Size MacSize
#define Rect MacRect
#import <QuartzCore/CAMetalLayer.h>
#import <UIKit/UIKit.h>
#undef Point
#undef Size
#undef Rect

#include "iosview.h"

IosWindow& g_iosWindow = static_cast<IosWindow&>(g_window);

namespace {
    NSString* fromLatin1(const std::string_view text)
    {
        return [[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSISOLatin1StringEncoding];
    }
}

void IosWindow::attachLayer(void* metalLayer, const int width, const int height, const float scale)
{
    m_layer = metalLayer;
    m_size = Size(width, height);
    m_pendingSize = m_size;
    m_displayDensity = m_pendingScale = scale;
}

void IosWindow::init()
{
    const EGLAttrib displayAttributes[] = { EGL_PLATFORM_ANGLE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE, EGL_NONE };
    m_eglDisplay = eglGetPlatformDisplay(EGL_PLATFORM_ANGLE_ANGLE, reinterpret_cast<void*>(EGL_DEFAULT_DISPLAY), displayAttributes);
    if (m_eglDisplay == EGL_NO_DISPLAY || !eglInitialize(m_eglDisplay, nullptr, nullptr))
        g_logger.fatal("Unable to initialize EGL: {}", eglGetError());

    const EGLint configAttributes[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
        EGL_NONE
    };
    EGLConfig config = nullptr;
    EGLint count = 0;
    if (!eglChooseConfig(m_eglDisplay, configAttributes, &config, 1, &count) || count < 1)
        g_logger.fatal("Failed to choose EGL config: {}", eglGetError());

    m_eglSurface = eglCreateWindowSurface(m_eglDisplay, config, (__bridge EGLNativeWindowType)(__bridge CALayer*)m_layer, nullptr);
    if (m_eglSurface == EGL_NO_SURFACE)
        g_logger.fatal("Unable to create EGL surface: {}", eglGetError());

    const EGLint contextAttributes[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
    m_eglContext = eglCreateContext(m_eglDisplay, config, EGL_NO_CONTEXT, contextAttributes);
    if (m_eglContext == EGL_NO_CONTEXT || !eglMakeCurrent(m_eglDisplay, m_eglSurface, m_eglSurface, m_eglContext))
        g_logger.fatal("Unable to create EGL context: {}", eglGetError());

    m_minimumSize = Size(640, 360);
    m_created = m_visible = m_focused = true;
    setVerticalSync(true);
}

void IosWindow::terminate()
{
    m_visible = false;
    if (!m_eglDisplay)
        return;
    eglMakeCurrent(m_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroySurface(m_eglDisplay, m_eglSurface);
    eglDestroyContext(m_eglDisplay, m_eglContext);
    eglTerminate(m_eglDisplay);
    m_eglDisplay = m_eglSurface = m_eglContext = nullptr;
}

void IosWindow::swapBuffers()
{
    @autoreleasepool {
        eglSwapBuffers(m_eglDisplay, m_eglSurface);
    }
}

void IosWindow::setVerticalSync(const bool enable)
{
    m_vsync = enable;
    if (m_eglDisplay)
        eglSwapInterval(m_eglDisplay, enable ? 1 : 0);
}

void IosWindow::displayFatalError(const std::string_view message)
{
    NSLog(@"GDMOT: %@", fromLatin1(message));
}

void IosWindow::poll()
{
    std::vector<NativeEvent> events;
    {
        std::unique_lock lock(m_mutex);
        // iOS kills an app that uses the GPU in the background: stop here, between two frames, until it is back
        while (!m_active) {
            m_parked = true;
            m_condition.notify_all();
            m_condition.wait(lock);
        }
        m_parked = false;
        events.swap(m_events);
    }

    updateSize();

    for (const auto& event : events) {
        switch (event.type) {
            case EventType::Text:
                if (m_onInputEvent) {
                    m_inputEvent.reset(Fw::KeyTextInputEvent);
                    m_inputEvent.keyText = event.text;
                    m_onInputEvent(m_inputEvent);
                }
                break;
            case EventType::KeyDown:
                processKeyDown(event.key);
                break;
            case EventType::KeyUp:
                processKeyUp(event.key);
                break;
            default: {
                const auto action = event.type == EventType::TouchDown ? TouchAction::Down
                    : event.type == EventType::TouchUp ? TouchAction::Up
                    : event.type == EventType::TouchCancel ? TouchAction::Cancel : TouchAction::Move;
                processTouch(action, event.finger, Point(event.pos.x / m_displayDensity, event.pos.y / m_displayDensity));
                break;
            }
        }
    }

    fireKeysPress();
}

void IosWindow::updateSize()
{
    Size size;
    {
        std::scoped_lock lock(m_mutex);
        if (!m_resized)
            return;
        m_resized = false;
        size = m_pendingSize;
        m_displayDensity = m_pendingScale;
    }
    if (size == m_size || !size.isValid())
        return;
    m_size = size;
    if (m_onResize)
        m_onResize(m_size);
}

void IosWindow::surfaceResized(const int width, const int height, const float scale)
{
    std::scoped_lock lock(m_mutex);
    m_pendingSize = Size(width, height);
    m_pendingScale = scale;
    m_resized = true;
}

void IosWindow::pushEvent(NativeEvent event)
{
    std::scoped_lock lock(m_mutex);
    m_events.emplace_back(std::move(event));
}

void IosWindow::setActive(const bool active)
{
    std::unique_lock lock(m_mutex);
    m_active = active;
    m_condition.notify_all();
    if (!active) // the timeout covers a game that has not reached its main loop yet
        m_condition.wait_for(lock, std::chrono::seconds(2), [this] { return m_parked || m_active; });
}

void IosWindow::showKeyboard(const Rect& field)
{
    const float pixels = field.bottom() * m_displayDensity;
    dispatch_async(dispatch_get_main_queue(), ^{
        OTGameView* view = [OTGameView shared];
        [view showKeyboardForFieldAt:pixels / view.contentScaleFactor];
    });
}

void IosWindow::hideKeyboard()
{
    dispatch_async(dispatch_get_main_queue(), ^{ [[OTGameView shared] hideKeyboard]; });
}

void IosWindow::setClipboardText(const std::string_view text)
{
    NSString* value = fromLatin1(text);
    dispatch_async(dispatch_get_main_queue(), ^{ UIPasteboard.generalPasteboard.string = value; });
}

std::string IosWindow::getClipboardText()
{
    NSString* value = UIPasteboard.generalPasteboard.string;
    NSData* data = [value dataUsingEncoding:NSISOLatin1StringEncoding allowLossyConversion:YES];
    return data ? std::string(static_cast<const char*>(data.bytes), data.length) : std::string();
}

std::string iosBaseDir()
{
    static const std::string dir = [] {
        NSURL* url = [NSFileManager.defaultManager URLForDirectory:NSApplicationSupportDirectory
                                                          inDomain:NSUserDomainMask
                                                 appropriateForURL:nil
                                                            create:YES
                                                             error:nil];
        url = [url URLByAppendingPathComponent:@"GDMOT" isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:nil];
        // everything here can be downloaded again: it must not fill the player's iCloud backup
        [url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
        return std::string(url.path.UTF8String) + "/";
    }();
    return dir;
}

void iosOpenUrl(const std::string& url)
{
    NSURL* target = [NSURL URLWithString:fromLatin1(url)];
    if (!target)
        return;
    dispatch_async(dispatch_get_main_queue(), ^{ [UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil]; });
}

#endif
