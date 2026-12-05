# Flags SetText(text, r, g, b, true): the newer game client errors when
# alpha (the 5th argument) is true or false; the wrap flag goes 6th.
# Usage: python3 tools/check_settext.py [folder...]
import re, sys, pathlib
# SetText(text, r, g, b, a, wrap): flag calls whose 5th argument is true/false (wrap put in alpha's place).
def args(s, i):
    depth, cur, out, j = 0, '', [], i
    while j < len(s):
        ch = s[j]
        if ch in '([{': depth += 1
        elif ch in ')]}':
            if depth == 0: out.append(cur.strip()); return out
            depth -= 1
        elif ch == '"' or ch == "'":
            k = j + 1
            while k < len(s) and s[k] != ch:
                k += 2 if s[k] == '\\' else 1
            cur += s[j:k+1]; j = k + 1; continue
        if ch == ',' and depth == 0: out.append(cur.strip()); cur = ''
        else: cur += ch
        j += 1
    return out
bad = 0
for root in sys.argv[1:] or ["."]:
    for p in pathlib.Path(root).rglob('*.lua'):
        if '/tests/' in str(p): continue
        for n, line in enumerate(p.read_text(errors='ignore').splitlines(), 1):
            for m in re.finditer(r'(?:Tooltip\w*|\w+):SetText\(', line):
                a = args(line, m.end())
                if len(a) == 5 and a[4] in ('true', 'false'):
                    bad += 1; print(f'{p}:{n}: {line.strip()}')
sys.exit(1 if bad else 0)
