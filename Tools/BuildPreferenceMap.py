"""Map old byte offsets only where the spelling and all candidate positions are unchanged."""
from pathlib import Path
import subprocess


def rows(data):
    offset = 0
    for line in data.splitlines(keepends=True):
        key, values = line.rstrip(b"\n").split(b"\t")
        yield key, (offset + len(key) + 1, values)
        offset += len(line)


old = subprocess.check_output(["git", "show", "a99fcd538c1821ac0ccff7a08785527ae81754f2:Resources/Pinyin.tsv"])
current = dict(rows(Path("Resources/Pinyin.tsv").read_bytes()))
previous = None
for spelling, (offset, words) in rows(old):
    if b" " not in words:
        continue  # A single candidate could never have been recorded.
    new_offset, new_words = current.get(spelling, (0, None))
    delta = new_offset - offset if words == new_words else "skip"
    if delta != previous:
        print(offset, delta, sep="\t")
        previous = delta
