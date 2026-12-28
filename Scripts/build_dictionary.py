#!/usr/bin/env python3
"""Compile a local, deterministic Quick dictionary from the two bundled MIT data sets."""
from collections import defaultdict, Counter
from itertools import product
from pathlib import Path
import hashlib, json, math, sys

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "Data"
DEST = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "Build"
DEST.mkdir(parents=True, exist_ok=True)
for name, want in {
    "cj3-special.txt": "b5b0f1e69ba8438bb2a640b013f60fe0ad778a46bd8601daa3ab68f1319f68df",
    "phrase.occ": "00984578d38b756fa85a7129c545d88dbe5c7ab4f3ae6b1d86cc6722ae2c83cc",
}.items():
    if hashlib.sha256((DATA/name).read_bytes()).hexdigest() != want:
        raise SystemExit(f"{name}: upstream checksum mismatch")

def rows(name):
    for line in (DATA/name).read_text(encoding="utf-8-sig").splitlines():
        if line.startswith("#"):
            continue
        fields = line.split()
        if len(fields) == 2:
            yield fields

def han(c):
    return len(c) == 1 and (0x3400 <= ord(c) <= 0x9fff or 0xf900 <= ord(c) <= 0xfaff or 0x20000 <= ord(c) <= 0x323af)

codes = defaultdict(list)
for full, char in rows("cj3-special.txt"):
    if not han(char) or not full.isascii() or not full.isalpha() or full.startswith("z"):
        continue
    code = full[0] if len(full) == 1 else full[0] + full[-1]
    if code not in codes[char]:
        codes[char].append(code)

freq = {w: int(n) for w, n in rows("phrase.occ")}
for word, count in rows("local.tsv"):
    assert all(c in codes for c in word), word
    freq[word] = max(int(count), freq.get(word, 0))
for c in codes:
    freq.setdefault(c, 0)

# Apply a known root confusion only to the indicated character, not to
# every occurrence of a key in the dictionary. Keep Quick.tsv unchanged.
aliases = defaultdict(list)
for line in (DATA / "variants.tsv").read_text(encoding="utf-8").splitlines():
    if not line.strip() or line.startswith("#"):
        continue
    char, standard, alternate = line.split()
    if (standard not in codes.get(char, ()) or alternate in codes[char] or
            len(standard) != len(alternate) or not alternate.isascii() or
            not alternate.isalpha() or not alternate.islower()):
        raise ValueError(f"Invalid character alias: {line!r}")
    aliases[char, standard].append(alternate)

# A continuation never becomes a normal Quick entry. Compile the alternatives
# into ordered, unique next characters for each intermediate prefix.
continuations = defaultdict(list)
for line in (DATA / "associations.tsv").read_text(encoding="utf-8").splitlines():
    if not line.strip() or line.startswith("#"):
        continue
    prefix, *tails = line.split()
    if not tails or len(tails) != len(set(tails)):
        raise ValueError(f"Missing or duplicate continuation: {line!r}")
    for tail in tails:
        if prefix == "-":
            if len(tail) > 10 or not all(map(han, tail)):
                raise ValueError(f"Invalid association exclusion: {tail!r}")
            if tail not in continuations["-"]:
                continuations["-"].append(tail)
            continue
        word = prefix + tail
        if len(word) > 10 or not all(c in codes for c in word):
            raise ValueError(f"Invalid continuation: {word!r}")
        for i in range(len(prefix), len(word)):
            options = continuations[word[:i]]
            if word[i] not in options:
                options.append(word[i])

items = []
variants = set()
stats = Counter()
for word, count in freq.items():
    if not 1 <= len(word) <= 10 or not all(c in codes for c in word):
        continue
    # A single code can also be part of a two-key character. Keep the boundary
    # bitmap so an explicit apostrophe can filter paths without disabling words.
    stats["characters" if len(word) == 1 else "phrases"] += 1
    for parts in product(*(codes[c] for c in word)):
        k = "".join(parts)
        bit = pos = 0
        for p in parts:
            pos += len(p)
            bit |= 1 << (pos - 1)
        # Each occurrence can take its own reading (e.g. 看看 and 每年).
        # Never apply a substitution transitively or past a word boundary.
        if any((c, p) in aliases for c, p in zip(word, parts)) and not any(
                blocked in word for blocked in continuations.get("-", ())):
            readings = [(p, *aliases.get((c, p), ())) for c, p in zip(word, parts)]
            for reading in product(*readings):
                if reading != parts:
                    variants.add(("".join(reading), k, word))
        score = math.log(count + 0.35) - 16.5 + min(2.3*(len(word)-1), 6.7)
        if len(word) == 1 and count == 0:
            try: word.encode("big5hkscs")
            except UnicodeEncodeError: score -= 2.6
        if len(word) > 1:
            score -= 0.65 * sum(len(p) == 1 for p in parts)
        score -= 0.32 * sum(codes[c].index(p) for c, p in zip(word, parts))
        items.append((k, -round(score*100), word, bit))
items.sort()
stats["rows"] = len(items)
stats["keys"] = len(set(item[0] for item in items))
with (DEST/"Quick.tsv").open("w", encoding="utf-8", newline="\n") as stream:
    for key, neg, word, mask in items:
        stream.write(f"{key}\t{mask}\t{-neg}\t{word}\n")
with (DEST/"Variants.tsv").open("w", encoding="utf-8", newline="\n") as stream:
    for row in sorted(variants):
        stream.write("\t".join(row) + "\n")
with (DEST/"Associations.tsv").open("w", encoding="utf-8", newline="\n") as stream:
    for prefix, chars in sorted(continuations.items()):
        stream.write("\t".join([prefix] + chars) + "\n")
assert stats['characters'] >= 25000 and stats['phrases'] >= 135000
(DEST/'dictionary.json').write_text(json.dumps(dict(stats), sort_keys=True, indent=2)+'\n')
print(dict(stats))
