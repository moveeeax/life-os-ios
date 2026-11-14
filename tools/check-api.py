#!/usr/bin/env python3
"""Every API route the app calls must exist in life-os-cpp's docs/openapi.yaml.

Reads route literals from App/ and the methods next to them, and compares
with the spec's paths under /api/v1. An interpolation \\(...) stands for one
or more segments (a repository's owner/name, a verb picked at run time); a
literal followed by `+` gets one more segment. A literal with no method next
to it (a cache key) only has to begin some spec path. Exit 1 lists what the
spec lacks.

The spec comes from the life-os-cpp checkout beside this repository, its
working tree, so a server branch checked out there is what the client is
held to. LIFE_OS_CPP overrides the checkout's path.
"""
import os, re, subprocess, sys, pathlib

ios = pathlib.Path(__file__).resolve().parent.parent
cpp = pathlib.Path(os.environ.get("LIFE_OS_CPP", ios.parent / "life-os-cpp"))
spec_file = cpp / "docs" / "openapi.yaml"
if not spec_file.exists():
    sys.exit(f"no spec at {spec_file}; set LIFE_OS_CPP to the life-os-cpp checkout")

behind = subprocess.run(["git", "-C", str(cpp), "rev-list", "--count", "HEAD..@{u}"],
                        capture_output=True, text=True).stdout.strip()
if behind not in ("", "0"):
    print(f"warning: {cpp} is {behind} commits behind its upstream (as of its last fetch)", file=sys.stderr)

METHODS = ("get", "post", "put", "patch", "delete")
spec = {}  # normalized path -> set of methods
current = None
for line in spec_file.read_text().splitlines():
    m = re.match(r"^  (/api/v1/\S+):\s*$", line)
    if m:
        current = re.sub(r"\{[^}]+\}", "{}", m.group(1)[len("/api/v1/"):])
        spec.setdefault(current, set())
        continue
    if re.match(r"^  \S", line) or re.match(r"^\S", line):
        current = None
        continue
    m = re.match(r"^    (get|post|put|patch|delete):\s*$", line)
    if m and current is not None:
        spec[current].add(m.group(1).upper())

roots = {p.split("/")[0] for p in spec}
literal = re.compile(r'"((?:[a-z][a-z0-9_-]*)(?:/(?:[a-z0-9_.-]+|\\\([^"()]*(?:\([^"()]*\))?[^"()]*\)))*)"')
verbs = re.compile(r'"(GET|POST|PUT|PATCH|DELETE)"')

def normalize(path):
    return re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "{}", path)

def fits(client, server):
    """client segments, "{}" taking one or more server segments."""
    if not client:
        return not server
    if not server:
        return False
    head, rest = client[0], client[1:]
    if head == "{}":
        return any(fits(rest, server[n:]) for n in range(1, len(server) + 1))
    return head == server[0] and fits(rest, server[1:])

def lookup(path):
    """Spec paths the client path can be, with their methods."""
    want = path.split("/")
    return [p for p in spec if fits(want, p.split("/"))]

missing, checked = [], 0
for src in sorted((ios / "App").rglob("*.swift")):
    for no, line in enumerate(src.read_text().splitlines(), 1):
        if line.lstrip().startswith("//"):
            continue
        for m in literal.finditer(line):
            raw = m.group(1)
            if raw.split("/")[0] not in roots or "/" not in raw and raw not in spec:
                continue
            path = normalize(raw)
            if line[m.end():].lstrip().startswith("+"):
                path += "/{}"
            before = line[max(0, m.start() - 80):m.start()]
            said = verbs.findall(before)
            if said:
                methods = set(said)
            elif re.search(r"\bget\(\s*$", before):
                methods = {"GET"}
            elif re.search(r"\b(delete)\(\s*$", before):
                methods = {"DELETE"}
            else:
                methods = set()
            checked += 1
            where = f"{src.relative_to(ios)}:{no}"
            found = lookup(path)
            if not methods and not found and any(p.startswith(path + "/") for p in spec):
                continue
            if not found:
                missing.append(f"{where}: {path} is not in the spec")
                continue
            has = set().union(*(spec[p] for p in found))
            for verb in sorted(methods - has):
                missing.append(f"{where}: {verb} {path} is not in the spec (it has {', '.join(sorted(has)) or 'no methods'})")

if missing:
    print(f"{spec_file}: {len(missing)} of {checked} client routes not found", file=sys.stderr)
    print("\n".join(missing), file=sys.stderr)
    sys.exit(1)
print(f"{checked} client routes found in {spec_file}")
