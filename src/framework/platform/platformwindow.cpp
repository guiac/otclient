/*
 * Copyright (c) 2010-2026 OTClient <https://github.com/edubart/otclient>
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 * THE SOFTWARE.
 */

#include "platformwindow.h"

#include "framework/core/clock.h"
#include "framework/core/eventdispatcher.h"
#include "framework/stdext/time.h"
#include "framework/graphics/image.h"

#ifdef WIN32
#include "win32window.h"
WIN32Window window;
#elif defined ANDROID
#include "androidwindow.h"
AndroidWindow window;
#elif defined OTCLIENT_IOS
#include "ioswindow.h"
IosWindow window;
#elif defined __EMSCRIPTEN__
#include "browserwindow.h"
BrowserWindow window;
#elif defined __APPLE__
#include "cocoawindow.h"
CocoaWindow window;
#else
#include "x11window.h"
#include <framework/core/clock.h>
X11Window window;
#endif

PlatformWindow& g_window = window;

int PlatformWindow::loadMouseCursor(const std::string& file, const Point& hotSpot)
{
    const auto& image = Image::load(file);
    if (!image) {
        g_logger.traceError("unable to load cursor image file {}", file);
        return -1;
    }

    if (image->getBpp() != 4) {
        g_logger.error("The cursor image must have 4 channels");
        return -1;
    }

    return internalLoadMouseCursor(image, hotSpot);
}

void PlatformWindow::setTitleBarColor(int r, int g, int b)
{
    setTitleBarColor(Color(r, g, b));
}

void PlatformWindow::setTitleBarColor(float r, float g, float b)
{
    setTitleBarColor(Color(r, g, b));
}

void PlatformWindow::setTitleBarColorRGB(uint8_t r, uint8_t g, uint8_t b)
{
    setTitleBarColor(Color(r, g, b));
}

void PlatformWindow::setTouchPad(const Rect& rect, const bool floating)
{
    std::scoped_lock lock(m_touchPadMutex);
    m_touchPad = rect;
    m_touchPadFloating = floating;
    if (!rect.isValid())
        m_touchPadFinger = -1;
}

bool PlatformWindow::isTouchPadPressed()
{
    std::scoped_lock lock(m_touchPadMutex);
    return m_touchPadFinger != -1 && (!m_touchPadFloating || m_touchPadMoved);
}

Point PlatformWindow::getTouchPadOrigin()
{
    std::scoped_lock lock(m_touchPadMutex);
    return m_touchPadOrigin;
}

Point PlatformWindow::getTouchPadPosition()
{
    std::scoped_lock lock(m_touchPadMutex);
    return m_touchPadPos;
}

void PlatformWindow::processTouch(const TouchAction action, const int finger, const Point& pos)
{
    constexpr int dragThreshold = 10;

    ticks_t tapTicks = 0;
    Point tapPos;
    {
        std::scoped_lock lock(m_touchPadMutex);
        if (action == TouchAction::Down && m_touchPadFinger == -1 && m_touchPad.isValid() && m_touchPad.contains(pos)) {
            m_touchPadFinger = finger;
            m_touchPadOrigin = pos;
            m_touchPadMoved = false;
            m_touchPadTicks = stdext::millis();
        }
        if (finger == m_touchPadFinger) {
            m_touchPadPos = pos;
            if (std::abs(pos.x - m_touchPadOrigin.x) > dragThreshold || std::abs(pos.y - m_touchPadOrigin.y) > dragThreshold)
                m_touchPadMoved = true;
            if (action == TouchAction::Down || action == TouchAction::Move)
                return;
            m_touchPadFinger = -1;
            if (action == TouchAction::Cancel || !m_touchPadFloating || m_touchPadMoved || m_mouseFinger != -1)
                return;
            tapTicks = m_touchPadTicks;
            tapPos = m_touchPadOrigin;
        }
    }

    if (tapTicks != 0) {
        processTouchAsMouse(TouchAction::Down, finger, tapPos);
        m_touchPressTicks = tapTicks;
        processTouchAsMouse(TouchAction::Up, finger, tapPos);
        return;
    }
    if (action == TouchAction::Cancel) {
        if (finger == m_mouseFinger) {
            m_touchDragging = true; // never the right click of a long press
            processTouchAsMouse(TouchAction::Up, finger, Point(-10000, -10000));
        }
        return;
    }
    processTouchAsMouse(action, finger, pos);
}

void PlatformWindow::processTouchAsMouse(const TouchAction action, const int finger, const Point& pos)
{
    constexpr int dragThreshold = 15;
    constexpr int longPressMs = 500;

    if (action == TouchAction::Down && m_mouseFinger == -1)
        m_mouseFinger = finger;
    if (finger != m_mouseFinger)
        return;

    m_inputEvent.reset();
    auto button = Fw::MouseLeftButton;
    if (action == TouchAction::Down) {
        m_touchPressTicks = stdext::millis();
        m_touchPressPos = pos;
        m_touchDragging = false;
        m_mouseButtonStates |= 1 << Fw::MouseLeftButton;
        m_inputEvent.type = Fw::MousePressInputEvent;
    } else if (action == TouchAction::Move) {
        if (std::abs(pos.x - m_touchPressPos.x) > dragThreshold || std::abs(pos.y - m_touchPressPos.y) > dragThreshold)
            m_touchDragging = true;
        button = Fw::MouseNoButton;
        m_inputEvent.type = Fw::MouseMoveInputEvent;
    } else {
        m_mouseFinger = -1;
        if (!m_touchDragging && stdext::millis() > m_touchPressTicks + longPressMs) {
            m_mouseButtonStates &= ~(1 << Fw::MouseLeftButton);
            button = Fw::MouseRightButton;
        }
        m_inputEvent.type = Fw::MouseReleaseInputEvent;
        g_dispatcher.addEvent([this, button] { m_mouseButtonStates &= ~(1 << button); });
    }

    m_inputEvent.mouseButton = button;
    m_inputEvent.mouseMoved = pos - m_inputEvent.mousePos;
    m_inputEvent.mousePos = pos;
    if (m_onInputEvent)
        m_onInputEvent(m_inputEvent);
}

void PlatformWindow::updateUnmaximizedCoords()
{
    if (!isMaximized() && !isFullscreen()) {
        m_unmaximizedPos = m_position;
        m_unmaximizedSize = m_size;
    }
}

void PlatformWindow::processKeyDown(Fw::Key keyCode)
{
    if (keyCode == Fw::KeyUnknown)
        return;

#if defined(__APPLE__)
    if (keyCode == Fw::KeyMeta) {
        m_inputEvent.keyboardModifiers |= Fw::KeyboardPrimaryModifier;
        return;
    }
    if (keyCode == Fw::KeyAlt) {
        m_inputEvent.keyboardModifiers |= Fw::KeyboardAltModifier;
        return;
    }
    if (keyCode == Fw::KeyCtrl) {
        m_inputEvent.keyboardModifiers |= Fw::KeyboardCtrlModifier;
        return;
    }
#else
    if (keyCode == Fw::KeyCtrl) {
        m_inputEvent.keyboardModifiers |= Fw::KeyboardCtrlModifier;
        m_inputEvent.keyboardModifiers |= Fw::KeyboardPrimaryModifier;
        return;
    }
    if (keyCode == Fw::KeyAlt) {
        m_inputEvent.keyboardModifiers |= Fw::KeyboardAltModifier;
        return;
    }
    if (keyCode == Fw::KeyMeta) {
        m_inputEvent.keyboardModifiers |= Fw::KeyboardMetaModifier;
        return;
    }
#endif
    if (keyCode == Fw::KeyShift) {
        m_inputEvent.keyboardModifiers |= Fw::KeyboardShiftModifier;
        return;
    }

    if (m_keyInfo[keyCode].state)
        return;

    m_keyInfo[keyCode].state = true;
    m_keyInfo[keyCode].lastTicks = -1;

    m_inputEvent.reset(Fw::KeyDownInputEvent);
    m_inputEvent.type = Fw::KeyDownInputEvent;
    m_inputEvent.keyCode = keyCode;

    if (m_onInputEvent) {
        m_onInputEvent(m_inputEvent);

        m_inputEvent.reset(Fw::KeyPressInputEvent);
        m_inputEvent.keyCode = keyCode;
        m_keyInfo[keyCode].lastTicks = g_clock.millis();
        m_keyInfo[keyCode].firstTicks = g_clock.millis();
        m_onInputEvent(m_inputEvent);
    }
}

void PlatformWindow::processKeyUp(Fw::Key keyCode)
{
    if (keyCode == Fw::KeyUnknown)
        return;

#if defined(__APPLE__)
    if (keyCode == Fw::KeyMeta) {
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardPrimaryModifier;
        return;
    }
    if (keyCode == Fw::KeyAlt) {
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardAltModifier;
        return;
    }
    if (keyCode == Fw::KeyCtrl) {
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardCtrlModifier;
        return;
    }
#else
    if (keyCode == Fw::KeyCtrl) {
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardCtrlModifier;
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardPrimaryModifier;
        return;
    }
    if (keyCode == Fw::KeyAlt) {
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardAltModifier;
        return;
    }
    if (keyCode == Fw::KeyMeta) {
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardMetaModifier;
        return;
    }
#endif
    if (keyCode == Fw::KeyShift) {
        m_inputEvent.keyboardModifiers &= ~Fw::KeyboardShiftModifier;
        return;
    }
    if (keyCode == Fw::KeyNumLock) {
        for (uint8_t k = Fw::KeyNumpad0; k <= Fw::KeyNumpad9; ++k) {
            if (m_keyInfo[static_cast<Fw::Key>(k)].state)
                processKeyUp(static_cast<Fw::Key>(k));
        }
    }

    if (!m_keyInfo[keyCode].state)
        return;

    m_keyInfo[keyCode].state = false;

    if (m_onInputEvent) {
        m_inputEvent.reset(Fw::KeyUpInputEvent);
        m_inputEvent.keyCode = keyCode;
        m_onInputEvent(m_inputEvent);
    }
}

void PlatformWindow::releaseAllKeys()
{
    for (size_t keyCode = 0; keyCode < Fw::KeyLast; ++keyCode) {
        const bool pressed = m_keyInfo[keyCode].state;
        if (!pressed)
            continue;

        processKeyUp(static_cast<Fw::Key>(keyCode));
    }

    m_inputEvent.keyboardModifiers = 0;
    m_mouseButtonStates = 0;
}

void PlatformWindow::fireKeysPress()
{
    // avoid massive checks
    if (m_keyPressTimer.ticksElapsed() < 2)
        return;

    m_keyPressTimer.restart();

    const auto now = g_clock.millis();
    for (size_t keyCode = 0; keyCode < Fw::KeyLast; ++keyCode) {
        auto& keyInfo = m_keyInfo[keyCode];

        const bool pressed = keyInfo.state;

        if (!pressed)
            continue;

        const ticks_t lastPressTicks = keyInfo.lastTicks;
        const ticks_t firstKeyPress = keyInfo.firstTicks;
        if (now - lastPressTicks >= keyInfo.delay) {
            if (m_onInputEvent) {
                m_inputEvent.reset(Fw::KeyPressInputEvent);
                m_inputEvent.keyCode = static_cast<Fw::Key>(keyCode);
                m_inputEvent.autoRepeatTicks = now - firstKeyPress;
                m_onInputEvent(m_inputEvent);
            }
            keyInfo.lastTicks = now;
        }
    }
}
