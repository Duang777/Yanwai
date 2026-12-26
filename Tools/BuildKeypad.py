"""Build the offline digit-to-spelling index from the existing, licensed resources."""
from collections import defaultdict
from pathlib import Path
import sqlite3
import sys

ROOT = Path(__file__).resolve().parents[1]
CODES = str.maketrans("abcdefghijklmnopqrstuvwxyz", "22233344455566677778889999")
PREFERRED = """
我 你 他 她 的 是 有 了 好 在 就 会 去 来 说 和 要 不 吗 人 中 爱 给 见 没 对 行 等 到 还 再 用 那 也 想 能 家 哪 做 吃 回 多 大 小 现 请 发 天 让 明 这 什 下 点 都 起 晚 上 早 走 先 我是 一起 我想要 我要 现在 工作 中国 公园 再见 我们 今天 明天 你好
我想 我用 手机 给我 发个 开会 一下 可以 在吗 谢谢 等等我 我在路上了 我想去 你在哪
我快到了 明天见 早上好 晚上好 晚安 早安 辛苦了 我来吧 今天有空吗 我想去博物馆 谢谢你
明天开会 你好吗 朋友 我知道了 我爱你 没问题 不好意思 多少钱 下午 我要去 帮我开窗 地铁 银行 出差 长沙 地点 地址 音乐 了解
""".split()


def build(corpus):
    freq = {}
    for line in Path(corpus).read_text(encoding="utf8").splitlines():
        word, count, *_ = line.split()
        freq[word] = int(count)
    for i, word in enumerate(PREFERRED):
        freq[word] = 10_000_000 - i

    groups = defaultdict(list)
    for tag, path in [("p", "Resources/Pinyin.tsv"), ("s", "Keyboard/PinyinShortcuts.tsv")]:
        for row in (ROOT / path).read_text(encoding="utf8").splitlines():
            key, words = row.split("\t")
            first = words.split()[0]
            # Index initials here. Longer mixed spellings are still available on QWERTY.
            if tag == "s" and len(key) != len(first):
                continue
            groups[tag + key.translate(CODES)].append((-freq.get(first, 0), key))

    with sqlite3.connect((ROOT / "Resources/Words.sqlite").as_uri() + "?mode=ro", uri=True) as db:
        for (term,) in db.execute("SELECT term FROM words WHERE length(term) BETWEEN 3 AND 24"):
            if term.isascii() and term.isalpha():
                groups["e" + term.translate(CODES)].append((0, term))

    for key in sorted(groups):
        print(key + "\t" + " ".join(word for _, word in sorted(groups[key])))


if __name__ == "__main__":
    build(sys.argv[1])
