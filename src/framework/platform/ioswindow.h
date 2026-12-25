/*
 * iOS window: UIKit owns the main thread, the game runs on its own thread (as on Android) and draws with
 * OpenGL ES 3 through ANGLE on top of Metal. Touches and text cross from UIKit to the game through a queue.
 */

#pragma once

#ifdef OTCLIENT_IOS

#include "platformwindow.h"

#include <condition_variable>
#include <mutex>
#include <vector>

class IosWindow : public PlatformWindow
{
public:
    enum class EventType { TouchDown, TouchUp, TouchCancel, TouchMove, Text, KeyDown, KeyUp };

    struct NativeEvent
    {
        EventType type;
        Point pos{};
        std::string text{};
        Fw::Key key{ Fw::KeyUnknown };
        int finger{ 0 };
    };

    void init() override;
    void terminate() override;
    void move(const Point& /*pos*/) override {}
    void resize(const Size& /*size*/) override {}
    void show() override {}
    void hide() override {}
    void maximize() override {}
    void poll() override;
    void swapBuffers() override;
    void showMouse() override {}
    void hideMouse() override {}
    void displayFatalError(std::string_view message) override;
    void setMouseCursor(int /*cursorId*/) override {}
    void restoreMouseCursor() override {}
    void setTitle(std::string_view /*title*/) override {}
    void setMinimumSize(const Size& minimumSize) override { m_minimumSize = minimumSize; }
    void setFullscreen(bool /*fullscreen*/) override {}
    void setVerticalSync(bool enable) override;
    void setIcon(const std::string& /*iconFile*/) override {}
    void setClipboardText(std::string_view text) override;
    Size getDisplaySize() override { return m_size; }
    std::string getClipboardText() override;
    std::string getPlatformType() override { return "IOS-EGL"; }

    // called by UIKit, on the main thread
    void attachLayer(void* metalLayer, int width, int height, float scale);
    void surfaceResized(int width, int height, float scale);
    void pushEvent(NativeEvent event);
    void setActive(bool active); // false returns only after the game thread stopped drawing

    // called by the game
    void showKeyboard(const Rect& field); // field in interface pixels, to keep it above the keyboard
    void hideKeyboard();

protected:
    int internalLoadMouseCursor(const ImagePtr& /*image*/, const Point& /*hotSpot*/) override { return 0; }

private:
    void updateSize();

    void* m_layer{ nullptr };
    void* m_eglDisplay{ nullptr };
    void* m_eglSurface{ nullptr };
    void* m_eglContext{ nullptr };

    std::mutex m_mutex;
    std::condition_variable m_condition;
    std::vector<NativeEvent> m_events;
    Size m_pendingSize;
    float m_pendingScale{ 1.f };
    bool m_resized{ false };
    bool m_active{ true };
    bool m_parked{ false };
};

extern IosWindow& g_iosWindow;

// Folder where the game lives (scripts, images and settings), always writable; ends with a slash.
std::string iosBaseDir();
void iosOpenUrl(const std::string& url);

#endif
