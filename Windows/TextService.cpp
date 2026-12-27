// Native, apartment-threaded TSF adapter. No global hooks or registry writes.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <msctf.h>
#include <inputscope.h>
#include <wrl/client.h>
#include <atomic>
#include <bitset>
#include <memory>
#include <new>
#include "Popup.hpp"

using Microsoft::WRL::ComPtr;
using namespace yanwai;
namespace {
constexpr CLSID serviceId{0x6759d6ad, 0x25ef, 0x48c5, {0xb3,0x26,0x94,0xaf,0xcf,0x59,0x12,0xe8}};
HMODULE module = nullptr;
std::atomic<long> objects{0};

struct Counted {
    std::atomic<ULONG> refs{1};
    Counted() { ++objects; }
    virtual ~Counted() { --objects; }
    ULONG release() {
        auto n = --refs;
        if (!n) delete this;
        return n;
    }
};

Text resourceFolder() {
    wchar_t path[32768];
    const auto n = GetModuleFileNameW(module, path, ARRAYSIZE(path));
    if (!n || n >= ARRAYSIZE(path)) return {};
    Text result(reinterpret_cast<const char16_t*>(path), n);
    const auto split = result.find_last_of(u"\\/");
    return split == Text::npos ? Text{} : result.substr(0, split + 1);
}

bool sameObject(IUnknown* a, IUnknown* b) {
    ComPtr<IUnknown> left, right;
    return a && b && SUCCEEDED(a->QueryInterface(IID_PPV_ARGS(&left))) &&
           SUCCEEDED(b->QueryInterface(IID_PPV_ARGS(&right))) && left.Get() == right.Get();
}

bool enabledContext(ITfContext* context) {
    TF_STATUS status{};
    if (FAILED(context->GetStatus(&status)) || (status.dwDynamicFlags & TS_SD_READONLY)) return false;
    ComPtr<ITfCompartmentMgr> compartments;
    if (FAILED(context->QueryInterface(IID_PPV_ARGS(&compartments)))) return false;
    for (const auto& id : {GUID_COMPARTMENT_KEYBOARD_DISABLED, GUID_COMPARTMENT_EMPTYCONTEXT}) {
        ComPtr<ITfCompartment> item;
        if (FAILED(compartments->GetCompartment(id, &item))) return false;
        VARIANT value{};
        const HRESULT hr = item->GetValue(&value);
        const bool blocked = FAILED(hr) || (value.vt != VT_EMPTY &&
            (value.vt != VT_I4 || value.lVal != 0));
        VariantClear(&value);
        if (blocked) return false;
    }
    return true;
}

bool ordinaryField(ITfContext* context, TfEditCookie cookie, ITfRange* range) {
    // Require positive evidence of ordinary text. No assumption about unknown scopes.
    HWND focus = GetFocus();
    if (!focus) return false;
    wchar_t name[80]{};
    if (!GetClassNameW(focus, name, ARRAYSIZE(name))) return false;
    const bool edit = !_wcsicmp(name, L"Edit") || !_wcsnicmp(name, L"RichEdit", 8);
    if (edit && ((GetWindowLongPtrW(focus, GWL_STYLE) & (ES_PASSWORD | ES_READONLY)) ||
                 SendMessageW(focus, EM_GETPASSWORDCHAR, 0, 0))) return false;
    ComPtr<ITfReadOnlyProperty> property;
    if (FAILED(context->GetAppProperty(GUID_PROP_INPUTSCOPE, &property)) || !property) return false;
    VARIANT value{};
    const HRESULT hr = property->GetValue(cookie, range, &value);
    ComPtr<ITfInputScope> scope;
    const bool unspecified = SUCCEEDED(hr) && value.vt == VT_EMPTY;
    if (hr == S_OK && value.vt == VT_UNKNOWN && value.punkVal)
        value.punkVal->QueryInterface(IID_PPV_ARGS(&scope));
    VariantClear(&value);
    if (!scope) return unspecified && edit;
    InputScope* kinds = nullptr;
    UINT count = 0;
    const HRESULT result = scope->GetInputScopes(&kinds, &count);
    bool allowed = SUCCEEDED(result) && kinds && count > 0;
    for (UINT i = 0; allowed && i < count; ++i)
        allowed = kinds[i] == IS_DEFAULT || kinds[i] == IS_CHAT;
    CoTaskMemFree(kinds);
    return allowed;
}

Input translate(WPARAM vk, LPARAM flags) {
    for (int key : {VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN})
        if (GetKeyState(key) & 0x8000) return {Key::Other};
    if (GetKeyState(VK_CAPITAL) & 1) return {Key::Other};
    const bool repeat = (flags & (1L << 30)) != 0;
    if (vk >= 'A' && vk <= 'Z') return {Key::Letter, static_cast<int>(vk) + 32, repeat};
    if (vk >= '1' && vk <= '5') return {Key::Candidate, static_cast<int>(vk) - '0', repeat};
    switch (vk) {
    case VK_BACK: return {Key::Backspace, 0, repeat};
    case VK_ESCAPE: return {Key::Escape, 0, repeat};
    case VK_SPACE: return {Key::Space, 0, repeat};
    case VK_RETURN: return {Key::Enter, 0, repeat};
    default: return {Key::Other};
    }
}

class Service final : public ITfTextInputProcessor, public ITfKeyEventSink,
                      public ITfThreadMgrEventSink, public ITfTextEditSink,
                      public ITfThreadFocusSink, public ITfEditSession, private Counted, private Host {
    ComPtr<ITfThreadMgr> manager_;
    ComPtr<ITfKeystrokeMgr> keys_;
    ComPtr<ITfSource> threadSource_, editSource_;
    ComPtr<ITfContext> context_;
    std::unique_ptr<Session> session_;
    TfClientId client_ = TF_CLIENTID_NULL;
    DWORD threadCookie_ = TF_INVALID_COOKIE, editCookie_ = TF_INVALID_COOKIE;
    DWORD focusCookie_ = TF_INVALID_COOKIE;
    TfEditCookie lock_ = 0;
    bool keySink_ = false, requesting_ = false, handled_ = false;
    bool inserted_ = false, ran_ = false;
    uint64_t generation_ = 0;
    Input pending_{Key::Other};
    std::bitset<256> eaten_;
    Popup popup_;

    bool heldConfirmation(WPARAM vk, Input key) const {
        return vk < eaten_.size() && eaten_[vk] && key.repeated &&
               (key.kind == Key::Space || key.kind == Key::Candidate || key.kind == Key::Enter);
    }

    void invalidate() {
        ++generation_;
        if (session_) session_->reset(*this);
        eaten_.reset();
    }

    void detach() {
        invalidate();
        if (editSource_ && editCookie_ != TF_INVALID_COOKIE)
            editSource_->UnadviseSink(editCookie_);
        editCookie_ = TF_INVALID_COOKIE;
        editSource_.Reset();
        context_.Reset();
    }

    bool bind(ITfContext* context) {
        if (sameObject(context_.Get(), context)) return true;
        detach();
        if (!context || FAILED(context->QueryInterface(IID_PPV_ARGS(&editSource_))) ||
            FAILED(editSource_->AdviseSink(IID_ITfTextEditSink, static_cast<ITfTextEditSink*>(this),
                                            &editCookie_))) return false;
        context_ = context;
        return true;
    }

    bool focused() const {
        ComPtr<ITfDocumentMgr> doc;
        ComPtr<ITfContext> top;
        return manager_ && context_ && manager_->GetFocus(&doc) == S_OK && doc &&
               doc->GetTop(&top) == S_OK && sameObject(top.Get(), context_.Get());
    }

    ComPtr<ITfRange> selection() const {
        if (!focused() || !enabledContext(context_.Get())) return {};
        TF_SELECTION selected{};
        ULONG found = 0;
        const auto hr = context_->GetSelection(lock_, TF_DEFAULT_SELECTION, 1, &selected, &found);
        ComPtr<ITfRange> range;
        range.Attach(selected.range);
        BOOL empty = FALSE;
        if (hr != S_OK || found != 1 || !range || selected.style.fInterimChar ||
            FAILED(range->IsEmpty(lock_, &empty)) || !empty ||
            !ordinaryField(context_.Get(), lock_, range.Get())) return {};
        return range;
    }

    std::optional<Cursor> cursor() override {
        auto range = selection();
        ComPtr<ITfRangeACP> acp;
        LONG start = 0, length = 0;
        if (!range || FAILED(range.As(&acp)) || FAILED(acp->GetExtent(&start, &length)) ||
            length != 0 || start < 0) return std::nullopt;
        return Cursor{generation_, start};
    }

    bool insert(const Text& text) override {
        auto range = selection();
        if (!range || FAILED(range->SetText(lock_, 0, reinterpret_cast<LPCWSTR>(text.data()),
                                             static_cast<LONG>(text.size())))) return false;
        inserted_ = true;
        // Once SetText has succeeded the key must never be replayed, even
        // if the host declines to move the selection or changes focus.
        if (SUCCEEDED(range->Collapse(lock_, TF_ANCHOR_END)) && focused()) {
            TF_SELECTION next{range.Get(), {TF_AE_NONE, FALSE}};
            context_->SetSelection(lock_, 1, &next);
        }
        return true;
    }

    void hide() override { popup_.hide(); }

    bool present(const Panel& panel) override {
        auto range = selection();
        ComPtr<ITfContextView> view;
        RECT caret{};
        BOOL clipped = FALSE;
        if (!range || FAILED(context_->GetActiveView(&view)) || !view ||
            FAILED(view->GetTextExt(lock_, range.Get(), &caret, &clipped)) || clipped ||
            caret.bottom <= caret.top || !focused()) {
            hide();
            return false;
        }
        if (popup_.show(caret, panel)) return true;
        hide();
        return false;
    }

public:
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** out) override {
        if (!out) return E_POINTER;
        *out = nullptr;
        if (iid == IID_IUnknown || iid == IID_ITfTextInputProcessor)
            *out = static_cast<ITfTextInputProcessor*>(this);
        else if (iid == IID_ITfKeyEventSink) *out = static_cast<ITfKeyEventSink*>(this);
        else if (iid == IID_ITfThreadMgrEventSink) *out = static_cast<ITfThreadMgrEventSink*>(this);
        else if (iid == IID_ITfThreadFocusSink) *out = static_cast<ITfThreadFocusSink*>(this);
        else if (iid == IID_ITfTextEditSink) *out = static_cast<ITfTextEditSink*>(this);
        else if (iid == IID_ITfEditSession) *out = static_cast<ITfEditSession*>(this);
        else return E_NOINTERFACE;
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override { return release(); }

    HRESULT STDMETHODCALLTYPE Activate(ITfThreadMgr* manager, TfClientId client) override {
        if (!manager || manager_) return E_UNEXPECTED;
        try {
            session_ = std::make_unique<Session>(resourceFolder());
        } catch (...) { return E_OUTOFMEMORY; }
        if (!session_->ready()) return E_FAIL;
        manager_ = manager;
        client_ = client;
        if (FAILED(manager_.As(&threadSource_)) || FAILED(manager_.As(&keys_)) ||
            FAILED(threadSource_->AdviseSink(IID_ITfThreadMgrEventSink,
                static_cast<ITfThreadMgrEventSink*>(this), &threadCookie_)) ||
            FAILED(threadSource_->AdviseSink(IID_ITfThreadFocusSink,
                static_cast<ITfThreadFocusSink*>(this), &focusCookie_)) ||
            FAILED(keys_->AdviseKeyEventSink(client_, this, TRUE))) {
            Deactivate();
            return E_FAIL;
        }
        keySink_ = true;
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE Deactivate() override {
        detach();
        if (keySink_) keys_->UnadviseKeyEventSink(client_);
        if (threadSource_ && focusCookie_ != TF_INVALID_COOKIE)
            threadSource_->UnadviseSink(focusCookie_);
        focusCookie_ = TF_INVALID_COOKIE;
        if (threadSource_ && threadCookie_ != TF_INVALID_COOKIE)
            threadSource_->UnadviseSink(threadCookie_);
        keySink_ = false;
        threadCookie_ = TF_INVALID_COOKIE;
        keys_.Reset();
        threadSource_.Reset();
        manager_.Reset();
        client_ = TF_CLIENTID_NULL;
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE OnSetThreadFocus() override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnKillThreadFocus() override { detach(); return S_OK; }
    HRESULT STDMETHODCALLTYPE OnSetFocus(BOOL foreground) override {
        if (!foreground) detach();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnSetFocus(ITfDocumentMgr*, ITfDocumentMgr*) override {
        detach();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnInitDocumentMgr(ITfDocumentMgr*) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnUninitDocumentMgr(ITfDocumentMgr*) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnPushContext(ITfContext*) override { detach(); return S_OK; }
    HRESULT STDMETHODCALLTYPE OnPopContext(ITfContext*) override { detach(); return S_OK; }
    HRESULT STDMETHODCALLTYPE OnEndEdit(ITfContext* ctx, TfEditCookie, ITfEditRecord* record) override {
        // OnEndEdit can run when our own synchronous lock is released.
        // Otherwise any selection or text edit breaks the segment chain.
        if (!session_ || session_->writing() || (requesting_ && inserted_) || !session_->active() ||
            !sameObject(ctx, context_.Get())) return S_OK;
        BOOL moved = FALSE;
        ComPtr<IEnumTfRanges> ranges;
        ComPtr<ITfRange> changed;
        ULONG count = 0;
        if (!record || FAILED(record->GetSelectionStatus(&moved)) || moved ||
            FAILED(record->GetTextAndPropertyUpdates(TF_GTP_INCL_TEXT, nullptr, 0, &ranges)) ||
            !ranges || FAILED(ranges->Next(1, &changed, &count)) || count) invalidate();
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE OnTestKeyDown(ITfContext*, WPARAM vk, LPARAM flags, BOOL* eat) override {
        const Input key = translate(vk, flags);
        *eat = session_ && (heldConfirmation(vk, key) || session_->wants(key));
        if (!*eat && !requesting_) invalidate();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnKeyDown(ITfContext* ctx, WPARAM vk, LPARAM flags, BOOL* eat) override {
        *eat = FALSE;
        if (!session_ || requesting_ || !bind(ctx)) return S_OK;
        pending_ = translate(vk, flags);
        if (heldConfirmation(vk, pending_)) { *eat = TRUE; return S_OK; }
        if (!session_->wants(pending_)) { invalidate(); return S_OK; }
        const bool writes = pending_.kind == Key::Space || pending_.kind == Key::Enter ||
                            pending_.kind == Key::Candidate;
        handled_ = inserted_ = ran_ = false;
        requesting_ = true;
        HRESULT result = E_FAIL;
        const auto hr = ctx->RequestEditSession(client_, this, TF_ES_SYNC |
                                (writes ? TF_ES_READWRITE : TF_ES_READ), &result);
        requesting_ = false;
        if (FAILED(hr) || FAILED(result)) invalidate();
        *eat = handled_ || inserted_;
        if (vk < eaten_.size()) eaten_[vk] = *eat != FALSE;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE DoEditSession(TfEditCookie cookie) override {
        if (!requesting_ || ran_ || !session_) return E_UNEXPECTED;
        ran_ = true;
        lock_ = cookie;
        try {
            handled_ = session_->handle(*this, pending_);
        } catch (...) {
            invalidate();
            return E_FAIL;
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnTestKeyUp(ITfContext*, WPARAM vk, LPARAM, BOOL* eat) override {
        *eat = vk < eaten_.size() && eaten_[vk];
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnKeyUp(ITfContext* ctx, WPARAM vk, LPARAM flags, BOOL* eat) override {
        OnTestKeyUp(ctx, vk, flags, eat);
        if (*eat) eaten_.reset(vk);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnPreservedKey(ITfContext*, REFGUID, BOOL* eat) override {
        *eat = FALSE;
        invalidate();
        return S_OK;
    }
};

class Factory final : public IClassFactory, private Counted {
public:
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** out) override {
        if (!out) return E_POINTER;
        *out = nullptr;
        if (iid != IID_IUnknown && iid != IID_IClassFactory) return E_NOINTERFACE;
        *out = static_cast<IClassFactory*>(this);
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override { return release(); }
    HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer, REFIID iid, void** out) override {
        if (outer) return CLASS_E_NOAGGREGATION;
        auto object = new(std::nothrow) Service;
        if (!object) return E_OUTOFMEMORY;
        const HRESULT hr = object->QueryInterface(iid, out);
        object->Release();
        return hr;
    }
    HRESULT STDMETHODCALLTYPE LockServer(BOOL lock) override {
        if (lock) ++objects; else --objects;
        return S_OK;
    }
};
} // namespace

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) module = instance;
    return TRUE;
}
STDAPI DllCanUnloadNow() { return objects.load() == 0 ? S_OK : S_FALSE; }
STDAPI DllGetClassObject(REFCLSID id, REFIID iid, void** out) {
    if (id != serviceId) return CLASS_E_CLASSNOTAVAILABLE;
    auto factory = new(std::nothrow) Factory;
    if (!factory) return E_OUTOFMEMORY;
    const auto hr = factory->QueryInterface(iid, out);
    factory->Release();
    return hr;
}
