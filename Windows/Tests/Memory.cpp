#include "../Session.hpp"
#include <cassert>
#include <iostream>

using namespace yanwai;
namespace {
struct Document final : Host {
    Text text = u"☀️ ";
    uint64_t id = 1;
    bool restricted = false, selection = false, visible = true;
    bool switchOnWrite = false, reject = false;
    int writes = 0;
    Session* reenter = nullptr;
    Panel panel;

    std::optional<Cursor> cursor() override {
        if (restricted || selection) return std::nullopt;
        return Cursor{id, static_cast<int32_t>(text.size())};
    }
    bool insert(const Text& value) override {
        if (reject) return false;
        ++writes;
        text += value;
        if (reenter) assert(!reenter->handle(*this, {Key::Space}));
        if (switchOnWrite) ++id;
        return true;
    }
    bool present(const Panel& p) override { panel = p; return visible; }
    void hide() override { panel = {}; }
};

void type(Session& session, Document& doc, const std::string& raw) {
    const auto before = doc.text;
    for (const char ch : raw) {
        assert(session.handle(doc, {Key::Letter, ch}));
        assert(!doc.panel.lesson);
        assert(doc.text == before);
    }
}

void confirm(Session& session, Document& doc, int index = 0) {
    assert(session.handle(doc, {index ? Key::Candidate : Key::Space, index}));
}
constexpr auto base = "wokaiwanhuizaigeinihuidianhua";
constexpr auto lesson = u"I’ll call you back after the meeting.";
}

int main() {
    Session missing(u"missing");
    assert(!missing.ready());
    Session session(u".");
    assert(session.ready());

    struct Case {
        std::vector<std::string> parts;
        Text chinese, english, focus;
        int choice = 0;
    };
    for (const Case& sample : std::vector<Case>{
        {{base}, u"我开完会再给你回电话", lesson, u"call you back"},
        {{"wokaiwanhui", "zaigeinihuidianhua"}, u"我开完会再给你回电话", lesson, u"call you back"},
        {{"wo", "kaiwanhui", "zai", "geini", "huidianhua"}, u"我开完会再给你回电话", lesson, u"call you back"},
        {{"wokaiwanhui", "buhuigeinihuidianhua"}, u"我开完会不会给你回电话",
         u"I won’t call you back after the meeting.", u"call you back"},
        {{"woxiake", "zaigeinihuixiaoxi"}, u"我下课再给你回消息",
         u"I’ll text you back after class.", u"text you back"},
        {{"wodaogongsi", "zaigeinifayoujian"}, u"我到公司再给你发邮件",
         u"I’ll email you when I get to the office.", u"email you"},
        {{"wochiwanwufanhou", "zaigeini", "dadianhua"}, u"我吃完午饭后再给你打电话",
         u"I’ll give you a call after lunch.", u"give you a call"},
        {{"woxiabanhouzaigeitafayoujian"}, u"我下班后再给她发邮件",
         u"I’ll email her after work.", u"email her", 2},
        {{"womangwan", "zaigeitahuidianhua"}, u"我忙完再给他回电话",
         u"I’ll call him back when I’m done.", u"call him back", 1}
    }) {
        Document doc;
        doc.reenter = &session;
        session.reset(doc);
        const auto before = doc.text;
        for (size_t i = 0; i < sample.parts.size(); ++i) {
            type(session, doc, sample.parts[i]);
            confirm(session, doc, i + 1 == sample.parts.size() ? sample.choice : 0);
            assert(doc.writes == static_cast<int>(i + 1));
        }
        assert(doc.text == before + sample.chinese);
        assert(doc.panel.lesson && doc.panel.line == sample.english && doc.panel.focus == sample.focus);
        assert(!doc.panel.detail.empty());
        assert(!session.wants({Key::Space}));
        type(session, doc, "n");
        assert(doc.panel.focus.empty() && doc.panel.line == u"n");
        assert(session.handle(doc, {Key::Escape}));
        assert(doc.panel.line.empty() && doc.text == before + sample.chinese);
    }
    std::cout << "PASS 9 full, segmented, negative and alternate candidate lessons\n";

    {
        Document doc;
        session.reset(doc);
        type(session, doc, base);
        assert(session.handle(doc, {Key::Space, 0, true}) && doc.writes == 0);
        assert(!session.wants({Key::Candidate, 7}));
        confirm(session, doc);
        type(session, doc, "woxiakezaigeinihuixiaoxi");
        confirm(session, doc);
        assert(doc.writes == 2 && doc.panel.focus == u"text you back");
        type(session, doc, "wokaiwanhuix");
        assert(session.handle(doc, {Key::Backspace}));
        confirm(session, doc);
        assert(doc.text.substr(doc.text.size() - 4) == u"我开完会");
        assert(!session.handle(doc, {Key::Other}));
        type(session, doc, "zaigeinihuidianhua");
        confirm(session, doc);
        assert(!doc.panel.lesson); // a shortcut broke the earlier chain
    }
    {
        // Independent clients must never join each other's sentence fragments.
        Document first, second;
        Session other(u".");
        session.reset(first);
        type(session, first, "wokaiwanhui");
        confirm(session, first);
        type(other, second, "zaigeinihuidianhua");
        confirm(other, second);
        assert(!second.panel.lesson);
        type(session, first, "zaigeinihuidianhua");
        confirm(session, first);
        assert(first.panel.line == lesson);
    }
    {
        // Invalid byte counts are rejected before reading either buffer.
        auto engine = yw_create(u".", 1);
        assert(engine);
        char16_t sentinel = u'!';
        assert(!yw_lookup(engine, "x", 161, u"", 0));
        assert(!yw_lookup(engine, "x", 1, u"", -1));
        assert(yw_teach(engine, u"", 81) == -1);
        assert(yw_lookup(engine, "nihao", 5, u"", 0) > 0);
        assert(!yw_copy(engine, 0, &sentinel, 1) && sentinel == u'!');
        assert(!yw_copy(engine, -42, &sentinel, 1) && sentinel == u'!');
        yw_clear(engine);
        assert(!yw_copy(engine, 0, &sentinel, 1));
        yw_destroy(engine);
    }
    std::cout << "PASS consecutive sentences, independent contexts, ABI bounds and shortcuts\n";
    for (int scenario = 0; scenario < 6; ++scenario) {
        Document doc;
        session.reset(doc);
        type(session, doc, base);
        if (scenario == 0) ++doc.id;
        if (scenario == 1) doc.selection = true;
        if (scenario == 2) doc.restricted = true;
        if (scenario == 3) doc.text += u"外";
        if (scenario == 4) doc.switchOnWrite = true;
        if (scenario == 5) doc.reject = true;
        const bool accepted = session.handle(doc, {Key::Space});
        assert(accepted == (scenario == 4));
        assert(!doc.panel.lesson && doc.panel.line.empty());
        assert(!session.handle(doc, {Key::Space}));
        assert(doc.writes == (scenario == 4 ? 1 : 0));
    }
    Document doc;
    session.reset(doc);
    type(session, doc, "wokaiwanhui");
    confirm(session, doc);
    ++doc.id;
    type(session, doc, "zaigeinihuidianhua");
    confirm(session, doc);
    assert(!doc.panel.lesson);
    session.reset(doc);
    type(session, doc, base);
    confirm(session, doc);
    assert(doc.panel.lesson);
    assert(session.handle(doc, {Key::Escape}));
    assert(doc.panel.line.empty());
    doc.restricted = true;
    assert(!session.handle(doc, {Key::Letter, 'x'}));
    doc.restricted = false;
    doc.visible = false;
    assert(!session.handle(doc, {Key::Letter, 'x'}));
    assert(!session.wants({Key::Space}));
    doc.visible = true;
    type(session, doc, "hello");
    assert(session.handle(doc, {Key::Enter}));
    assert(doc.text.substr(doc.text.size() - 5) == u"hello" && !doc.panel.lesson);
    type(session, doc, "mima");
    confirm(session, doc);
    type(session, doc, base);
    confirm(session, doc);
    assert(!doc.panel.lesson);
    session.reset(doc);
    type(session, doc, "wokaiwanhui");
    confirm(session, doc);
    type(session, doc, "zaigeinifaduanxin");
    confirm(session, doc);
    assert(!doc.panel.lesson);
    assert(!session.wants({Key::Other}));
    std::cout << "PASS focus, selection, interruption, privacy, cancel and unknown actions\n";
}
