#!/usr/bin/env python3
"""Extract DesignTokens.swift and sync the YAML front matter in DESIGN.md.

Usage:
  python3 tools/design-token-sync.py --emit
  python3 tools/design-token-sync.py --render DESIGN.md
  python3 tools/design-token-sync.py --check DESIGN.md
"""
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOKENS = ROOT / "ios/ios-shell/Storage/DesignTokens.swift"
TEMPLATE = ROOT / "docs/research/x4/DESIGN.template.md"

BASE_SIZE = {
    "largeTitle": 34, "title": 28, "title2": 22, "title3": 20,
    "headline": 17, "body": 17, "callout": 16, "subheadline": 15,
    "footnote": 13, "caption": 12, "caption2": 11,
}
WEIGHT = {"semibold": 600, "bold": 700, "regular": 400, "medium": 500, "light": 300}


def enum_body(src, name):
    m = re.search(r"\benum\s+" + re.escape(name) + r"\s*\{", src)
    if not m:
        return ""
    start = m.end()
    depth = 1
    i = start
    while i < len(src) and depth:
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
        i += 1
    return src[start:i-1]


def normalize(expr):
    return re.sub(r"\s+", " ", expr).strip()


def parse_statics(body):
    lines = body.splitlines()
    out = {}
    i = 0
    while i < len(lines):
        line = lines[i]
        m = re.match(r"\s*(?:private\s+)?static\s+(let|var)\s+(\w+)(?:\s*:\s*[^=]+)?\s*=\s*(.*)$", line)
        if m:
            name, expr = m.group(2), m.group(3)
        else:
            m = re.match(r"\s*(?:private\s+)?static\s+var\s+(\w+)(?:\s*:\s*[^=]+)?\s*\{\s*(.*)$", line)
            if not m:
                i += 1
                continue
            name, expr = m.group(1), "{" + m.group(2)
        # capture multi-line computed property / closure
        depth = expr.count("{") - expr.count("}")
        while depth > 0 and i + 1 < len(lines):
            i += 1
            expr += " " + lines[i].strip()
            depth += lines[i].count("{") - lines[i].count("}")
        expr = normalize(expr)
        if expr.startswith("{") and expr.endswith("}"):
            expr = expr[1:-1].strip()
        out[name] = expr
        i += 1
    return out


def parse_num(expr):
    m = re.search(r"(-?\d+(?:\.\d+)?)", expr)
    return float(m.group(1)) if m else None


def parse_font(expr):
    m = re.search(r"Font\.(\w+)", expr)
    style = m.group(1) if m else "body"
    w = re.search(r"\.weight\(\.(\w+)\)", expr)
    weight = w.group(1) if w else "regular"
    return style, weight, BASE_SIZE.get(style, 17)


def parse_color(expr, name):
    # Keep the Swift expression, but turn it into a stable human/agent-readable role.
    e = normalize(expr)
    if name == "primary":
        return "Theme.accent"
    if name == "onPrimary":
        return "#FFFFFF"
    if name == "onPrimaryContainer":
        return "Theme.accent"
    if name == "primaryContainer":
        return "Theme.accent @ 14%"
    if e == ".primary":
        return "system.label"
    if "secondarySystemGroupedBackground" in e:
        return "system.secondarySystemGroupedBackground"
    if "systemGroupedBackground" in e:
        return "system.systemGroupedBackground"
    if "systemBackground" in e:
        return "system.systemBackground"
    if "systemRed" in e:
        return "system.systemRed"
    if "systemGreen" in e:
        return "system.systemGreen"
    if "systemOrange" in e:
        return "system.systemOrange"
    if "secondaryLabel" in e:
        return "system.secondaryLabel (high contrast: label)"
    if "accessibilityContrast" in e and "label.withAlphaComponent" in e:
        return "label @ 8% (high contrast: 22%)"
    if e == "Color.secondary.opacity(0.12)":
        return "secondary @ 12%"
    if e == "Color.secondary.opacity(0.14)":
        return "secondary @ 14%"
    if e in (".white", "Color.white"):
        return "#FFFFFF"
    if e == "Color.white.opacity(0.22)":
        return "#FFFFFF @ 22%"
    if e == "Color.black.opacity(0.55)":
        return "#000000 @ 55%"
    if e == "Color.black.opacity(0.12)":
        return "#000000 @ 12%"
    if e == "Color.black.opacity(0.35)":
        return "#000000 @ 35%"
    if e == "Color.black.opacity(0.62)":
        return "#000000 @ 62%"
    if e == "Color.white.opacity(0.78)":
        return "#FFFFFF @ 78%"
    if e == "Color.white.opacity(0.92)":
        return "#FFFFFF @ 92%"
    if e == "Color.white.opacity(0.2)":
        return "#FFFFFF @ 20%"
    if e == "Color.white.opacity(0.25)":
        return "#FFFFFF @ 25%"
    if e == "Color.white.opacity(0.9)":
        return "#FFFFFF @ 90%"
    if e == "Color.green.opacity(0.15)":
        return "system.green @ 15%"
    if e == "Color.orange.opacity(0.15)":
        return "system.orange @ 15%"
    if e == "Color.orange.opacity(0.85)":
        return "system.orange @ 85%"
    if "UIColor(white: 0.10" in e:
        return "rgb(10% white) @ 92%"
    if "UIColor(white: 0.16" in e:
        return "rgb(16% white) @ 78%"
    return e


def parse_motion(expr):
    m = re.search(r"Animation\.spring\(response:\s*([0-9.]+),\s*dampingFraction:\s*([0-9.]+)\)", expr)
    if m:
        r, d = float(m.group(1)), float(m.group(2))
        import math
        if 0 <= d < 1:
            zeta = d
            over = math.exp(-math.pi * zeta / math.sqrt(1 - zeta * zeta)) * 100
        else:
            over = 0.0
        return {"kind": "spring", "response": r, "damping": d, "overshoot": round(over, 2)}
    m = re.search(r"easeInOut\(duration:\s*([0-9.]+)\)", expr)
    if m:
        return {"kind": "easeInOut", "duration": float(m.group(1))}
    m = re.search(r"timingCurve\(([^)]*),\s*duration:\s*([0-9.]+)\)", expr)
    if m:
        nums = [float(x.strip()) for x in m.group(1).split(",") if x.strip()]
        return {"kind": "timingCurve", "points": nums, "duration": float(m.group(2))}
    return {"kind": "other", "raw": expr}


def extract():
    src = TOKENS.read_text(encoding="utf-8")
    fonts = parse_statics(enum_body(src, "Font"))
    space = parse_statics(enum_body(src, "Space"))
    radius = parse_statics(enum_body(src, "Radius"))
    palette = parse_statics(enum_body(src, "Palette"))
    motion = parse_statics(enum_body(src, "Motion"))
    glass = parse_statics(enum_body(src, "Glass"))
    row = parse_statics(enum_body(src, "Row"))
    haptic = parse_statics(enum_body(src, "Haptic"))
    hit = re.search(r"static let hitTarget: CGFloat = ([0-9.]+)", src)

    # function-local glass constants (not static lets, but normative)
    fill_direct = re.search(r"adaptiveWhite\(light:\s*([0-9.]+),\s*dark:\s*([0-9.]+),\s*highLight:\s*([0-9.]+),\s*highDark:\s*([0-9.]+)\)", enum_body(src, "Glass"))
    scheme = re.search(r"let top: Double = high \? \(dark \? ([0-9.]+) : ([0-9.]+)\) : \(dark \? ([0-9.]+) : ([0-9.]+)\)", enum_body(src, "Glass"))
    shadow = re.search(r"main: ShadowSpec\(color: \.black\.opacity\(([0-9.]+)\), radius: ([0-9.]+), y: ([0-9.]+)\)", enum_body(src, "Glass"))

    return {
        "fonts": fonts, "space": space, "radius": radius, "palette": palette,
        "motion": motion, "glass": glass, "row": row, "haptic": haptic,
        "hit_target": float(hit.group(1)) if hit else None,
        "fill_direct": fill_direct.groups() if fill_direct else None,
        "fill_scheme": scheme.groups() if scheme else None,
        "shadow": shadow.groups() if shadow else None,
    }


def kebab(name):
    return re.sub(r"(?<!^)(?=[A-Z])", "-", name).lower()


def emit_yaml(t):
    lines = ["version: alpha", "name: 听书 Tingshu",
             'description: "iOS 17+ SwiftUI audiobook app. Token values extracted from DesignTokens.swift."',
             "colors:"]
    for name, expr in t["palette"].items():
        lines.append(f'  {kebab(name)}: "{parse_color(expr, name)}"')
    lines.append("typography:")
    for name, expr in t["fonts"].items():
        style, weight, size = parse_font(expr)
        lines.append(f"  {kebab(name)}:")
        lines.append("    fontFamily: SF Pro")
        lines.append(f"    fontSize: {size}px")
        lines.append(f"    fontWeight: {WEIGHT.get(weight, 400)}")
        lines.append(f'    fontFeature: "SwiftUI .{style}"')
    lines.append("rounded:")
    for name, expr in t["radius"].items():
        v = parse_num(expr)
        if v is not None:
            lines.append(f"  {kebab(name)}: {v:g}px")
    lines.append("spacing:")
    for name, expr in t["space"].items():
        v = parse_num(expr)
        if v is not None:
            lines.append(f"  {kebab(name)}: {v:g}px")
    lines.append("motion:")
    for name, expr in t["motion"].items():
        m = parse_motion(expr)
        if m["kind"] == "spring":
            lines.append(f"  {kebab(name)}:")
            lines.append(f"    duration: {int(round(m['response']*1000))}ms")
            lines.append(f'    timingFunction: "spring(response: {m["response"]}, dampingFraction: {m["damping"]})"')
            lines.append(f"    x-response: {m['response']}")
            lines.append(f"    x-damping: {m['damping']}")
            lines.append(f"    x-overshoot: {m['overshoot']}%")
        elif m["kind"] == "easeInOut":
            lines.append(f"  {kebab(name)}:")
            lines.append(f"    duration: {int(m['duration']*1000)}ms")
            lines.append("    timingFunction: ease-in-out")
        elif m["kind"] == "timingCurve":
            lines.append(f"  {kebab(name)}:")
            lines.append(f"    duration: {int(m['duration']*1000)}ms")
            pts = ", ".join(f"{x:g}" for x in m["points"])
            lines.append(f'    timingFunction: "cubic-bezier({pts})"')
            lines.append(f"    x-control-points: [{pts}]")
    lines.append("x-glass:")
    for name in ("depthDim",):
        if name in t["glass"]:
            lines.append(f"  {kebab(name)}: {parse_num(t['glass'][name]):g}")
    for name, expr in t["row"].items():
        lines.append(f"  row-{kebab(name)}: {parse_num(expr):g}px")
    if t["fill_direct"]:
        a, b, c, d = t["fill_direct"]
        lines.append(f'  fill-direct-top: "light {a} / dark {b}; high-contrast {c}/{d}"')
    if t["fill_scheme"]:
        a, b, c, d = t["fill_scheme"]
        lines.append(f'  fill-scheme-top: "high: dark {a} / light {b}; standard: dark {c} / light {d}"')
    if t["shadow"]:
        o, r, y = t["shadow"]
        lines.append(f'  shadow-main: "black {o} / radius {r} / y {y}"')
    if t.get("hit_target") is not None:
        lines.append(f"x-hit-target: {t['hit_target']:g}px")
    lines.append("x-haptic:")
    for name, expr in t["haptic"].items():
        lines.append(f'  {kebab(name)}: "{expr}"')
    lines.append("components:")
    lines.append("  bottom-dock:")
    lines.append('    backgroundColor: "{x-glass.fill-scheme-top}"')
    lines.append('    rounded: "{rounded.full}"')
    lines.append("    height: 56px")
    lines.append("  mini-player:")
    lines.append('    backgroundColor: "{x-glass.fill-scheme-top}"')
    lines.append('    rounded: "{rounded.bar}"')
    lines.append("    height: 60px")
    lines.append("  glass-control:")
    lines.append('    backgroundColor: "{x-glass.fill-scheme-top}"')
    lines.append('    rounded: "{rounded.l}"')
    lines.append("    height: 40px")
    lines.append("    padding: 16px")
    lines.append("  list-row:")
    lines.append('    backgroundColor: "{colors.surface}"')
    lines.append('    textColor: "{colors.on-surface}"')
    lines.append("    height: 48px")
    lines.append("    padding: 16px")
    return "\n".join(lines)


def table(headers, rows):
    out = ["| " + " | ".join(headers) + " |"]
    out.append("|" + "|".join(["---"] * len(headers)) + "|")
    for r in rows:
        out.append("| " + " | ".join(str(x).replace("|", "\\|") for x in r) + " |")
    return "\n".join(out)


def render_tables(t):
    colors = table(["Token", "Swift value", "Role"], [
        (f"DS.Palette.{n}", parse_color(e, n), "color role") for n, e in t["palette"].items()
    ])
    fonts = table(["Token", "SwiftUI semantic style", "Base pt", "Weight", "Dynamic Type"], [
        (f"DS.Font.{n}", parse_font(e)[0], parse_font(e)[2], parse_font(e)[1], "yes")
        for n, e in t["fonts"].items()
    ])
    space = table(["Token", "pt", "Use"], [
        (f"DS.Space.{n}", parse_num(e), "layout") for n, e in t["space"].items()
    ])
    radius = table(["Token", "pt", "Use"], [
        (f"DS.Radius.{n}", parse_num(e), "shape") for n, e in t["radius"].items()
    ])
    def motion_desc(e):
        m = parse_motion(e)
        if m["kind"] == "spring":
            return f"spring {m['response']:.2f}s / damping {m['damping']:.3f}"
        if m["kind"] == "easeInOut":
            return f"easeInOut {int(m['duration']*1000)}ms"
        if m["kind"] == "timingCurve":
            pts = ",".join(f"{x:g}" for x in m["points"])
            return f"cubic-bezier({pts}) {int(m['duration']*1000)}ms"
        return m.get("raw", "?")
    motion = table(["Token", "Spec", "Overshoot", "Use"], [
        (f"DS.Motion.{n}", motion_desc(e), (str(parse_motion(e).get("overshoot", "-")) + "%" if parse_motion(e).get("overshoot") is not None else "-"), "motion")
        for n, e in t["motion"].items()
    ])
    glass_rows = []
    for n in ("depthDim",):
        if n in t["glass"]:
            glass_rows.append((f"DS.Glass.{n}", parse_num(t["glass"][n]), "depth dim"))
    for n, e in t["row"].items():
        glass_rows.append((f"DS.Glass.Row.{n}", parse_num(e), "row height"))
    if t["fill_direct"]:
        glass_rows.append(("DS.Glass.fill(material:)", " / ".join(t["fill_direct"]), "direct white top/mid high"))
    if t["fill_scheme"]:
        glass_rows.append(("DS.Glass.fill(material:scheme:contrast:)", " / ".join(t["fill_scheme"]), "scheme top values (high/standard, dark/light)"))
    if t["shadow"]:
        glass_rows.append(("DS.Glass.shadow().main", " / ".join(t["shadow"]), "opacity / radius / y"))
    glass = table(["Token", "Value", "Note"], glass_rows)
    return {"colors": colors, "fonts": fonts, "space": space, "radius": radius, "motion": motion, "glass": glass}


def load_yaml_front(path):
    text = Path(path).read_text(encoding="utf-8")
    m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    if not m:
        return None
    import yaml
    return yaml.safe_load(m.group(1))


def check(path):
    doc = load_yaml_front(path)
    if doc is None:
        print("NO_YAML")
        return 1
    t = extract()
    diffs = []
    for name, expr in t["space"].items():
        exp = parse_num(expr)
        got = doc.get("spacing", {}).get(kebab(name))
        if got is None or abs(float(str(got).replace("px", "")) - exp) > 0.001:
            diffs.append((f"spacing.{kebab(name)}", exp, got))
    for name, expr in t["radius"].items():
        exp = parse_num(expr)
        got = doc.get("rounded", {}).get(kebab(name))
        if got is None or abs(float(str(got).replace("px", "")) - exp) > 0.001:
            diffs.append((f"rounded.{kebab(name)}", exp, got))
    for name, expr in t["fonts"].items():
        style, weight, size = parse_font(expr)
        got = doc.get("typography", {}).get(kebab(name), {})
        if str(got.get("fontFeature", "")) != f"SwiftUI .{style}":
            diffs.append((f"typography.{kebab(name)}.fontFeature", f"SwiftUI .{style}", got.get("fontFeature")))
        if got.get("fontSize") != f"{size}px":
            diffs.append((f"typography.{kebab(name)}.fontSize", f"{size}px", got.get("fontSize")))
    for name, expr in t["motion"].items():
        m = parse_motion(expr)
        got = doc.get("motion", {}).get(kebab(name), {})
        if m["kind"] == "spring":
            if got.get("x-response") != m["response"]:
                diffs.append((f"motion.{kebab(name)}.x-response", m["response"], got.get("x-response")))
            if got.get("x-damping") != m["damping"]:
                diffs.append((f"motion.{kebab(name)}.x-damping", m["damping"], got.get("x-damping")))
        elif m["kind"] in ("easeInOut", "timingCurve"):
            if got.get("duration") != f"{int(m['duration']*1000)}ms":
                diffs.append((f"motion.{kebab(name)}.duration", f"{int(m['duration']*1000)}ms", got.get("duration")))
    if t.get("hit_target") is not None:
        got = doc.get("x-hit-target")
        if got != f"{t['hit_target']:g}px":
            diffs.append(("x-hit-target", f"{t['hit_target']:g}px", got))
    for name, expr in t["haptic"].items():
        got = doc.get("x-haptic", {}).get(kebab(name))
        if got != expr:
            diffs.append((f"x-haptic.{kebab(name)}", expr, got))
    for name, expr in t["palette"].items():
        exp = parse_color(expr, name)
        got = doc.get("colors", {}).get(kebab(name))
        if got != exp:
            diffs.append((f"colors.{kebab(name)}", exp, got))
    if diffs:
        print(f"DIFFS {len(diffs)}")
        for p, e, g in diffs:
            print(f"- {p}: expected {e!r}, got {g!r}")
        return 1
    print("PASS: DESIGN.md YAML matches DesignTokens.swift")
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--emit", action="store_true")
    ap.add_argument("--render", metavar="FILE")
    ap.add_argument("--check", metavar="FILE")
    args = ap.parse_args()
    t = extract()
    if args.emit:
        print(emit_yaml(t))
        return 0
    if args.render:
        tmpl = TEMPLATE.read_text(encoding="utf-8")
        tables = render_tables(t)
        out = tmpl.replace("{{YAML}}", emit_yaml(t))
        for k, v in tables.items():
            out = out.replace("{{" + k.upper() + "}}", v)
        Path(args.render).write_text(out, encoding="utf-8")
        print(f"WROTE {args.render}")
        return 0
    if args.check:
        return check(args.check)
    ap.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main())
