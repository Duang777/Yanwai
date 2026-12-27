#pragma once
#include "Engine.hpp"
#include <array>
#include <limits>
#include <optional>
#include <string>
#include <vector>

namespace yanwai {
using Text = std::u16string;

struct Cursor {
    uint64_t field;
    int32_t position;
    bool operator==(const Cursor& other) const {
        return field == other.field && position == other.position;
    }
};

struct Panel {
    Text line;
    Text focus;
    Text detail;
    bool lesson = false;
};

enum class Key { Letter, Candidate, Backspace, Escape, Space, Enter, Other };
struct Input {
    Key kind;
    int value = 0; // lowercase ASCII or one-based candidate index
    bool repeated = false;
};

// All calls occur on the owning TSF apartment, inside the current edit session.
// An unverifiable, selected or restricted field returns no cursor.
struct Host {
    virtual std::optional<Cursor> cursor() = 0;
    virtual bool insert(const Text& value) = 0;
    virtual bool present(const Panel& panel) = 0;
    virtual void hide() = 0;
    virtual ~Host() = default;
};

class Session {
    void* engine_;
    std::string raw_;
    std::vector<Text> choices_;
    Text prior_;
    std::optional<Cursor> expected_;
    uint64_t epoch_ = 0;
    bool suppressed_ = false;
    bool showing_ = false;
    bool writing_ = false;

    Text read(int slot) const {
        std::array<char16_t, 512> buffer{};
        const int32_t n = yw_copy(engine_, slot, buffer.data(), static_cast<int32_t>(buffer.size()));
        return Text(buffer.data(), static_cast<size_t>(n));
    }

    bool render(Host& host) {
        const int32_t n = yw_lookup(engine_, raw_.data(), static_cast<int32_t>(raw_.size()),
                                    prior_.data(), static_cast<int32_t>(prior_.size()));
        choices_.clear();
        Text list;
        for (int i = 0; i < n; ++i) {
            auto word = read(i);
            if (word.empty()) break;
            choices_.push_back(word);
            if (i) list += u"   ";
            list += static_cast<char16_t>('1' + i);
            list += u" " + word;
        }
        Text line(raw_.begin(), raw_.end());
        if (list.empty()) list = u"Enter  原拼";
        return host.present({line, {}, list, false});
    }

    bool commit(Host& host, const Cursor& before, const Input& key) {
        const bool literal = key.kind == Key::Enter || choices_.empty();
        const int slot = key.kind == Key::Candidate ? key.value - 1 : 0;
        Text value = literal ? Text(raw_.begin(), raw_.end()) : choices_[slot];
        const auto ticket = epoch_;
        raw_.clear();
        choices_.clear();
        host.hide();
        if (ticket != epoch_ || !same(host, before)) {
            reset(host);
            return false;
        }
        // A synchronous edit can re-enter focus and selection callbacks.
        // Consume the draft before the only call that writes to the document.
        struct WriteGuard {
            bool& writing;
            explicit WriteGuard(bool& flag) : writing(flag) { writing = true; }
            ~WriteGuard() { writing = false; }
        };
        bool accepted;
        {
            WriteGuard guard(writing_);
            accepted = host.insert(value);
        }
        if (!accepted || ticket != epoch_ || literal ||
            before.position > std::numeric_limits<int32_t>::max() - static_cast<int32_t>(value.size())) {
            reset(host);
            return accepted;
        }
        Cursor after{before.field, before.position + static_cast<int32_t>(value.size())};
        if (!same(host, after)) {
            reset(host);
            return true; // Never retry an accepted insert.
        }
        expected_ = after;
        if (suppressed_) return true;
        prior_ += value;
        const int result = yw_teach(engine_, prior_.data(), static_cast<int32_t>(prior_.size()));
        if (result < 0) {
            prior_.clear();
            suppressed_ = true;
        } else if (result > 0 && ticket == epoch_ && same(host, after)) {
            const Panel card{read(-1), read(-2), read(-3), true};
            prior_.clear(); // The next draft starts a new learning sentence.
            yw_clear(engine_);
            if (!card.focus.empty() && card.line.find(card.focus) != Text::npos)
                showing_ = host.present(card);
        }
        return true;
    }

    static bool same(Host& host, const Cursor& expected) {
        const auto actual = host.cursor();
        return actual && *actual == expected;
    }

public:
    explicit Session(const Text& folder)
        : engine_(yw_create(folder.data(), static_cast<int32_t>(folder.size()))) {}
    Session(const Session&) = delete;
    Session& operator=(const Session&) = delete;
    ~Session() { if (engine_) yw_destroy(engine_); }
    bool ready() const { return engine_ != nullptr; }
    bool writing() const { return writing_; }
    bool active() const { return expected_.has_value(); }

    void reset(Host& host) {
        ++epoch_;
        showing_ = suppressed_ = false;
        raw_.clear();
        choices_.clear();
        prior_.clear();
        expected_.reset();
        if (engine_) yw_clear(engine_);
        host.hide();
    }

    bool wants(const Input& key) const {
        if (!engine_ || writing_) return false;
        switch (key.kind) {
        case Key::Letter: return key.value >= 'a' && key.value <= 'z' && raw_.size() < 160;
        case Key::Escape: return !raw_.empty() || showing_;
        case Key::Candidate:
            return key.value >= 1 && static_cast<size_t>(key.value) <= choices_.size();
        case Key::Space: case Key::Enter: case Key::Backspace: return !raw_.empty();
        default: return false;
        }
    }

    bool handle(Host& host, const Input& key) {
        if (writing_) return false;
        const auto cursor = host.cursor();
        if (!cursor || cursor->position < 0 || !wants(key)) {
            reset(host);
            return false;
        }
        if (expected_ && !(*expected_ == *cursor)) {
            reset(host);
            if (key.kind != Key::Letter) return false;
        }
        if (key.kind == Key::Escape) {
            reset(host);
            return true;
        }
        if (key.repeated && key.kind != Key::Backspace && key.kind != Key::Letter) return true;
        expected_ = *cursor;
        showing_ = false;
        if (key.kind == Key::Letter || key.kind == Key::Backspace) {
            if (key.kind == Key::Letter) raw_ += static_cast<char>(key.value);
            else raw_.pop_back();
            if (raw_.empty()) {
                reset(host);
                return true;
            }
            if (render(host)) return true;
            reset(host);
            return false;
        }
        return commit(host, *cursor, key);
    }
};
} // namespace yanwai
