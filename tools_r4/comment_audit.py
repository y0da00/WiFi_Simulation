import sys


def scan(path):
    hits = []
    text = open(path, encoding="utf-8").read()
    i = 0
    n = len(text)
    line = 1
    while i < n:
        ch = text[i]
        if ch == "\n":
            line += 1
            i += 1
            continue
        if text.startswith('"""', i) or text.startswith("'''", i):
            q = text[i:i + 3]
            j = text.find(q, i + 3)
            j = n if j < 0 else j + 3
            line += text.count("\n", i, j)
            i = j
            continue
        if ch in "\"'":
            j = i + 1
            while j < n and text[j] != ch and text[j] != "\n":
                if text[j] == "\\":
                    j += 1
                j += 1
            i = j + 1
            continue
        if ch == "#":
            end = text.find("\n", i)
            end = n if end < 0 else end
            hits.append((line, text[i:end].strip()))
            i = end
            continue
        if text.startswith("//", i) or text.startswith("/*", i):
            hits.append((line, text[i:i + 40].strip()))
        i += 1
    return hits


total = 0
for p in sys.argv[1:]:
    h = scan(p)
    total += len(h)
    print("%-60s %d" % (p, len(h)))
    for ln, t in h[:8]:
        print("    line %d: %s" % (ln, t[:90]))
print("TOTAL COMMENT TOKENS:", total)
sys.exit(1 if total else 0)
