"""Build a compact, read-only word index. Inputs and licensing in docs/Dictionary.md."""
import csv
import re
import sqlite3
import sys
from pathlib import Path

phones = dict(zip(
    "AA AE AH AO AW AY B CH D DH EH ER EY F G HH IH IY JH K L M N NG OW OY P R S SH T TH UH UW V W Y Z ZH".split(),
    "ɑ æ ʌ ɔ aʊ aɪ b tʃ d ð ɛ ɝ eɪ f ɡ h ɪ iː dʒ k l m n ŋ oʊ ɔɪ p ɹ s ʃ t θ ʊ uː v w j z ʒ".split(),
))
phones.update(AH0="ə", ER0="ɚ")

def sound(phone):
    return phones.get(phone, phones.get(phone.rstrip("012"), ""))

readings = {}
for line in Path(sys.argv[2]).read_text().splitlines():
    word, *parts = line.partition("#")[0].split()
    if word.isalpha():
        readings[word] = "".join(map(sound, parts))

rows = []
for row in csv.DictReader(open(sys.argv[1], encoding="utf8")):
    word = row["word"]
    if not re.fullmatch("[a-z]{2,22}", word):
        continue
    freq = min(int(row[k] or 0) or 999999 for k in ("bnc", "frq"))
    if freq > 40000 and not row["tag"]:
        continue
    meanings = []
    for part in row["translation"].split(r"\n"):
        if part.startswith("["):
            continue
        part = re.sub(r"^[a-z. &/]+\. *", "", part)
        for gloss in re.split("[,，;；、]", part):
            gloss = gloss.strip()
            if re.fullmatch("[一-龥]{1,9}", gloss) and gloss not in meanings:
                meanings.append(gloss)
    if meanings:
        rows.append((freq, word, meanings[:6], row["exchange"]))
# Prefer the main sense for reverse lookup, then rank by frequency.
index = {}
for freq, word, meanings, _ in sorted(rows):
    ipa = readings.get(word, "")
    index[word] = (0, meanings[0], ipa)
    for rank, meaning in enumerate(meanings):
        if len(meaning) == 1:
            continue
        score = (rank, freq)
        if meaning not in index or score < index[meaning][0]:
            index[meaning] = (score, word, ipa)
# Common everyday senses and modern compounds.
for en, zh in (("umbrella","雨伞"), ("airport","机场"), ("supermarket","超市"), ("walk","散步"), ("overtime","加班"),
               ("subway","地铁"), ("station","车站"), ("cafe","咖啡馆"), ("break","休息"),
               ("deadline","截止日期"), ("reschedule","改期"), ("weekend","周末"), ("gym","健身房"),
               ("bookstore","书店"), ("company","公司"), ("bus","公交车"), ("taxi","出租车"), ("train","火车"),
               ("hotel","酒店"), ("computer","电脑"), ("phone","手机"), ("restaurant","餐厅"),
               ("office","办公室"), ("homework","作业"), ("project","项目"), ("tomorrow","明天")):
    index[zh] = (0, en, readings.get(en, ""))
    index[en] = (0, zh, readings.get(en, ""))
# Reuse the base gloss, but pronounce the actual inflected form if available.
for _, base, _, forms in sorted(rows):
    for form in forms.split("/"):
        kind, _, spelling = form.partition(":")
        if kind in {"s", "p", "d", "i", "3"} and re.fullmatch("[a-z]{2,25}", spelling):
            index.setdefault(spelling, (0, index[base][1], readings.get(spelling, "")))
path = Path(sys.argv[3])
if path.exists():
    raise SystemExit("Choose a new output path")
db = sqlite3.connect(path)
db.execute("CREATE TABLE words (term TEXT PRIMARY KEY, gloss TEXT NOT NULL, sound TEXT NOT NULL) WITHOUT ROWID")
db.executemany("INSERT INTO words VALUES (?, ?, ?)", ((key, *index[key][1:]) for key in sorted(index)))
db.commit()
db.execute("VACUUM")
db.close()
print(len(rows), "English entries;", len(index), "keys")
