#pragma once
#include "Session.hpp"
#include <windows.h>
#include <commctrl.h>
#include <algorithm>
#include <string>

namespace yanwai {
// Never attach an input queue, take capture or activate a new window.
class Popup {
    HWND window_ = nullptr;
    Panel panel_;
    ULONGLONG deadline_ = 0;
    int scale(int value) const {
        return MulDiv(value, static_cast<int>(GetDpiForWindow(window_)), 96);
    }
    static LRESULT CALLBACK dispatch(HWND hwnd, UINT msg, WPARAM w, LPARAM l,
                                     UINT_PTR, DWORD_PTR data) {
        auto self = reinterpret_cast<Popup*>(data);
        switch (msg) {
        case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
        case WM_NCHITTEST: return HTTRANSPARENT;
        case WM_ERASEBKGND: return 1;
        case WM_PAINT: self->paint(); return 0;
        case WM_TIMER:
            if (w == 1 && self->deadline_ && GetTickCount64() >= self->deadline_) self->hide();
            return 0;
        case WM_NCDESTROY:
            RemoveWindowSubclass(hwnd, dispatch, 1);
            self->window_ = nullptr;
            break;
        }
        return DefSubclassProc(hwnd, msg, w, l);
    }
    void paint() const {
        PAINTSTRUCT ps{};
        HDC dc = BeginPaint(window_, &ps);
        RECT body{};
        GetClientRect(window_, &body);
        FillRect(dc, &body, GetSysColorBrush(COLOR_INFOBK));
        SetBkMode(dc, TRANSPARENT);
        const auto draw = [&](const Text& text, int top, int bottom, bool bold) {
            HFONT f = CreateFontW(-scale(bold ? 17 : 15), 0, 0, 0, bold ? FW_BOLD : FW_NORMAL,
                                  FALSE, FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                                  CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Segoe UI");
            const auto previous = SelectObject(dc, f);
            RECT box{scale(12), scale(top), body.right - scale(12), scale(bottom)};
            SetTextColor(dc, GetSysColor(bold ? COLOR_HOTLIGHT : COLOR_INFOTEXT));
            static_assert(sizeof(wchar_t) == sizeof(char16_t));
            DrawTextW(dc, reinterpret_cast<LPCWSTR>(text.data()), static_cast<int>(text.size()),
                      &box, DT_NOPREFIX | DT_WORDBREAK | DT_END_ELLIPSIS | DT_EDITCONTROL);
            SelectObject(dc, previous);
            DeleteObject(f);
        };
        draw(panel_.line, 8, 56, false);
        draw(panel_.detail, 58, 109, true);
        EndPaint(window_, &ps);
    }
public:
    ~Popup() { if (window_) DestroyWindow(window_); }

    void hide() {
        deadline_ = 0;
        panel_ = {};
        if (window_) {
            KillTimer(window_, 1);
            ShowWindow(window_, SW_HIDE);
        }
    }
    bool show(const RECT& caret, const Panel& data) {
        if (!window_) {
            window_ = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT,
                                      L"STATIC", L"", WS_POPUP | WS_DISABLED | WS_BORDER,
                                      0, 0, 0, 0, nullptr, nullptr, nullptr, nullptr);
            if (!window_) return false;
            if (!SetWindowSubclass(window_, dispatch, 1, reinterpret_cast<DWORD_PTR>(this))) {
                DestroyWindow(window_);
                window_ = nullptr;
                return false;
            }
        }
        MONITORINFO mi{sizeof(MONITORINFO)};
        if (!GetMonitorInfoW(MonitorFromRect(&caret, MONITOR_DEFAULTTONEAREST), &mi)) return false;
        const RECT area = mi.rcWork;
        const LONG width = std::min<LONG>(scale(440), area.right - area.left);
        const LONG height = scale(115);
        if (width < scale(150) || area.bottom - area.top < height) return false;
        const LONG x = std::clamp(caret.left, area.left, area.right - width);
        const LONG y = caret.bottom + height + scale(6) <= area.bottom
                           ? caret.bottom + scale(6) : std::max<LONG>(area.top, caret.top - height - scale(6));
        panel_ = data;
        if (data.lesson) panel_.detail = data.focus + u"  ·  " + data.detail;
        KillTimer(window_, 1);
        deadline_ = data.lesson ? GetTickCount64() + 8000 : 0;
        if (data.lesson && !SetTimer(window_, 1, 8000, nullptr)) { hide(); return false; }
        if (!SetWindowPos(window_, HWND_TOPMOST, x, y, width, height, SWP_NOACTIVATE | SWP_SHOWWINDOW)) {
            hide();
            return false;
        }
        InvalidateRect(window_, nullptr, FALSE);
        return true;
    }
};
} // namespace yanwai
