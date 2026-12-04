#!/usr/bin/env python3
"""Static checks for PixelToy / PICO-8-style .p8 cartridges.

Catches the mistakes an LLM most often makes when generating a cart:
a broken file structure, missing game-loop functions, or calls to API
functions that do not exist (typo, invented function, or unguarded
device extension). This is a linter, not an emulator: a cart that
passes here still has to be loaded on a real device.

Usage:
    python validate_cart.py cart.p8 [more.p8 ...]

Exit code 0 = no errors (warnings allowed), 1 = at least one error.
"""

import re
import sys

HEADER_RE = re.compile(r"^pico-8 cartridge // http://www\.pico-8\.com\s*$")

# Sections seen in the wild; anything else is probably a typo.
KNOWN_SECTIONS = {
    "lua", "gfx", "gff", "map", "wsg", "spr", "sfx", "music",
    "label", "gpl", "splore",
}

# Core callable surface documented in references/api.md plus the stock
# PICO-8 built-ins the examples rely on. Keep in sync with api.md.
CORE_API = {
    # entry points
    "_init", "_update", "_draw", "_music",
    # input
    "btn", "btnp", "keyc",
    # drawing
    "cls", "pset", "pget", "line", "rect", "rectfill", "circ", "circfill",
    "spr", "sspr", "print", "map", "mget", "mset", "tline",
    "pal", "palt", "palp", "camera", "clip", "color", "gradient",
    # audio
    "sfx", "music", "sstop", "volume",
    # data / time / tables / math (stock PICO-8 built-ins)
    "time", "t", "tadd", "tdel", "all", "foreach", "add", "del", "deli",
    "count", "pack", "unpack", "srand", "cartdata", "printh", "sget",
    "menuitem", "keyc", "kset",
    "flr", "ceil", "abs", "sgn", "min", "max", "mid", "sin", "cos", "atan2",
    "atan0", "atan1", "sqrt", "pow", "log", "exp", "rnd", "rget", "sset",
    "band", "bnot", "bor", "bxor", "shl", "shr", "peek", "poke", "peek2",
    "poke2", "peek4", "poke4", "memget", "memset", "mem", "stat", "cstore",
    "dget", "dset", "run", "import", "lua_eval", "to_persistent_indexed",
    "from_persistent_indexed", "trk", "kprint", "tabToStr", "spget", "spset",
    "sppr", "wsg",
}

# Lua standard library the generated code may legitimately use.
LUA_STDLIB = {
    "print", "tonumber", "tostring", "type", "pairs", "ipairs", "next",
    "select", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal",
    "assert", "error", "pcall", "xpcall", "collectgarbage", "to_p8", "sub",
    "add", "del", "pack", "unpack",
}
# dotted roots that are acceptable (string.format etc.); io/os are NOT in the
# cartridge sandbox, so they fall through to the warning path.
DOTTED_OK_ROOTS = {"math", "table", "string", "coroutine"}

LUA_KEYWORDS = {
    "if", "then", "else", "elseif", "end", "for", "in", "do", "while",
    "repeat", "until", "return", "and", "or", "not", "local", "function",
    "goto", "break", "nil", "true", "false",
}

CALL_RE = re.compile(r"(?<![:.\w])([a-zA-Z_][a-zA-Z0-9_]*)\s*\(")
DOT_CALL_RE = re.compile(r"(?<![:.\w])([a-zA-Z_][a-zA-Z0-9_]*)\.[a-zA-Z_][a-zA-Z0-9_]*\s*\(")
FUNC_DEF_RE = re.compile(r"function\s+([a-zA-Z_][a-zA-Z0-9_.:]*)\s*\(")
ASSIGN_FN_RE = re.compile(r"(?:local\s+)?([a-zA-Z_][a-zA-Z0-9_]*)\s*=\s*function\b")


def strip_lua_noise(lua):
    """Remove comments and string literals so call scanning sees only code."""
    lua = re.sub(r"--\[\[.*?\]\]", " ", lua, flags=re.S)
    lua = re.sub(r"--[^\n]*", " ", lua)
    lua = re.sub(r"\[\[.*?\]\]", " ", lua, flags=re.S)
    lua = re.sub(r'"(?:\\.|[^"\\])*"', " ", lua)
    lua = re.sub(r"'(?:\\.|[^'\\])*'", " ", lua)
    return lua


def split_sections(lines):
    """Return (header_ok_lines_before_first_section, {section: [lines]})."""
    sections = {}
    current = None
    preamble = []
    for line in lines:
        m = re.match(r"^__([a-z]+)__$", line.strip())
        if m:
            current = m.group(1)
            sections[current] = []
        elif current is None:
            preamble.append(line)
        else:
            sections[current].append(line)
    return preamble, sections


def validate(path):
    errors, warnings = [], []
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as e:
        return [f"cannot read file: {e}"], []

    lines = text.splitlines()
    if not lines:
        return ["file is empty"], []

    preamble, sections = split_sections(lines)

    nonblank_pre = [l for l in preamble if l.strip()]
    if nonblank_pre:
        if not HEADER_RE.match(nonblank_pre[0].rstrip()):
            warnings.append("first line is not the standard cart header "
                            "('pico-8 cartridge // http://www.pico-8.com'); the "
                            "workbench usually still loads such carts, but keep "
                            "the header when generating new ones")

    unknown_sections = sorted(set(sections) - KNOWN_SECTIONS)
    for s in unknown_sections:
        errors.append(f"unknown section __{s}__ (typo? known: {', '.join(sorted(KNOWN_SECTIONS))})")
    if "lua" not in sections:
        errors.append("no __lua__ section -- a cart needs game code")

    if "lua" in sections:
        raw = "\n".join(sections["lua"])
        code = strip_lua_noise(raw)

        defined = set()
        for m in FUNC_DEF_RE.finditer(raw):
            defined.add(m.group(1).split(":")[-1].split(".")[-1])
        for m in ASSIGN_FN_RE.finditer(raw):
            defined.add(m.group(1))

        for fn in ("_update", "_draw"):
            if fn not in defined and not re.search(r"function\s+%s" % fn, raw):
                errors.append(f"{fn}() is not defined -- the device expects it")

        known = CORE_API | LUA_STDLIB | defined | LUA_KEYWORDS
        flagged = set()
        for m in CALL_RE.finditer(code):
            name = m.group(1)
            if name in known:
                continue
            # skip names that are actually part of a dotted stdlib call
            span_start = m.start(1)
            if span_start > 0 and code[span_start - 1] == ".":
                continue
            flagged.add(name)
        for m in DOT_CALL_RE.finditer(code):
            if m.group(1) not in DOTTED_OK_ROOTS:
                # user-table methods are fine; only warn on obvious sandbox escapes
                if m.group(1) in {"io", "os"}:
                    flagged.add(m.group(1) + ".* (not available in the cartridge sandbox)")
        for name in sorted(flagged):
            warnings.append(f"call to '{name}' is not in the documented API -- "
                            "verify against references/api.md (typo, invented "
                            "function, or unguarded device extension)")

    return errors, warnings


def main(argv):
    if len(argv) < 2:
        print(__doc__.strip())
        return 2
    failed = False
    for path in argv[1:]:
        errors, warnings = validate(path)
        status = "FAIL" if errors else ("WARN" if warnings else "OK")
        print(f"[{status}] {path}")
        for e in errors:
            print(f"  error: {e}")
        for w in warnings:
            print(f"  warning: {w}")
        failed = failed or bool(errors)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
