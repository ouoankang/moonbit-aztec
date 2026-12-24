#!/usr/bin/env python3
"""Cross-check moonbit-aztec against zxing-cpp 3.2.x in both directions.

What `moon test` cannot prove is that a symbol is readable by an independent,
production-grade decoder. This script builds a matrix of cases (ASCII, raw
binary, UTF-8 with automatic ECI 26, GS1/FNC1, forced layers, different ECC
percentages) and checks:

  A. ours -> zxing-cpp : render our matrix to an image, let zxing-cpp read it,
                         compare the decoded bytes with the input.
  B. zxing-cpp -> ours : take zxing-cpp's own matrix (parsed from the SVG it
                         emits), let our matrix decoder read it, compare bytes
                         and (for text) the decoded string.
  C. bit identity      : report how many ASCII/UTF-8 symbols are module-for-
                         module identical to zxing-cpp's encoder output.
  D. mirror image      : ISO/IEC 24778:2024 clause 4.2 b) makes mirror-image
                         decoding an inherent behaviour. Reflect our symbols
                         horizontally and check that our decoder reports
                         mirrored=true and that zxing-cpp also reads them.
  E. symbology id      : our DecodeResult.symbology_identifier() (clause 16.4)
                         is compared with zxing-cpp's symbology_identifier for
                         every encoded corpus symbol.
  F. reflectance rev.  : ISO/IEC 24778:2024 clause 4.2 a) makes reflectance
                         reversal an inherent behaviour. Invert every module
                         of our 28 symbols, verify our decoder reports
                         inverted=true, and check that zxing-cpp's general
                         reader (is_pure=False) reads back the exact bytes.
                         (is_pure=True skips polarity autodiscrimination.)
  Capacity boundaries : two 151x151 full-32 boundary payloads (2200 bytes at
                         ecc 0 / forced layer 32, and 1914 random bytes at the
                         recommended 23% minimum ECC) must be read back
                         byte-for-byte by BOTH our decoder and zxing-cpp.

Dependencies (not needed at build time or by the library):
    pip install zxing-cpp numpy

Usage:
    python scripts/verify_zxing.py
    python scripts/verify_zxing.py --report docs/zxing_report.json
"""

import argparse
import json
import os
import random
import re
import shutil
import string
import subprocess
import sys

import numpy as np
import zxingcpp

try:
    from importlib.metadata import version as _pkg_version

    ZXING_CPP_VERSION = _pkg_version("zxing-cpp")
except Exception:  # very old installers without package metadata
    ZXING_CPP_VERSION = "unknown"

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
MOON = os.environ.get("MOON", "moon")


def js_entry():
    """Builds the js CLI once and returns the command prefix to run it."""
    p = subprocess.run(
        [MOON, "build", "--target", "js"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if p.returncode != 0:
        sys.stderr.write(p.stdout + p.stderr)
        raise SystemExit("moon build --target js failed")
    js = os.path.join(ROOT, "_build", "js", "debug", "build", "cmd", "main", "main.js")
    if not os.path.exists(js):
        raise SystemExit("js entry not found: %s" % js)
    node = shutil.which("node")
    if not node:
        raise SystemExit("node is required to run the js CLI built by moon")
    return [node, js]


CMD = None


def cli(args):
    # bytes mode, not text=True: universal newline translation would turn the
    # decoded CRLF characters of a payload into bare LF and hide a real check.
    p = subprocess.run(
        CMD + args,
        cwd=ROOT,
        capture_output=True,
        timeout=600,
    )
    if p.returncode != 0:
        raise RuntimeError(
            "CLI failed (%s): %s"
            % (" ".join(args[:3]), p.stderr.decode("utf-8", "replace")[-400:])
        )
    out = p.stdout.decode("utf-8", "replace")
    # Drop only the single newline added by println; trailing CR/LF characters
    # that belong to a decoded payload must survive.
    return out[:-1] if out.endswith("\n") else out


def our_encode_rows(spec, extra=None):
    out = cli(["encode", spec, "--format", "text"] + (extra or []))
    rows = out.split("\n")
    if not rows or any(set(r) - set("#.") for r in rows):
        raise RuntimeError("encode did not return a matrix for %r: %r" % (spec[:30], out[:80]))
    return rows


def our_decode(rows):
    out = cli(["decode", "--ascii", ";".join(rows), "--format", "kv"])
    head, sep, rest = out.partition("\n")
    fields = {}
    for token in head.split(" "):
        if "=" in token:
            k, v = token.split("=", 1)
            fields[k] = v
    # The text line is printed raw, so it may itself contain newlines (CRLF
    # payloads decode to real line breaks); keep everything after "text=".
    if sep and rest.startswith("text="):
        fields["text"] = rest[5:]
    return fields


def rows_to_numpy(rows, scale=4, border=3):
    n = len(rows)
    total = n + 2 * border
    img = np.full((total * scale, total * scale), 255, dtype=np.uint8)
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch == "#":
                img[
                    (y + border) * scale : (y + border + 1) * scale,
                    (x + border) * scale : (x + border + 1) * scale,
                ] = 0
    return img


def zx_rows(bc):
    """Extracts zxing-cpp's module matrix from the SVG its writer emits."""
    svg = bc.to_svg()
    m = re.search(r'<svg[^>]*width="(\d+)" height="(\d+)"', svg)
    if not m:
        raise RuntimeError("unexpected SVG header")
    w, h = int(m.group(1)), int(m.group(2))
    grid = [["."] * w for _ in range(h)]
    d = re.search(r'<path d="([^"]*)"', svg)
    if d:
        for cmd in re.finditer(r"M(\d+) (\d+)h(\d+)v(\d+)h-?(\d+)Z", d.group(1)):
            x, y, ww, hh, _ = (int(v) for v in cmd.groups())
            for yy in range(y, y + hh):
                for xx in range(x, x + ww):
                    grid[yy][xx] = "#"
    return ["".join(r) for r in grid]


def make_cases():
    rng = random.Random(20261218)
    cases = []

    def text_case(name, text, extra=None):
        cases.append(
            {
                "name": name,
                "kind": "text",
                "spec": "text:" + text,
                "extra": extra or [],
                "expect_bytes": text.encode("utf-8"),
                "zx_content": text,
                "zx_kwargs": {},
                "text": text,
            }
        )

    def bytes_case(name, data, extra=None):
        cases.append(
            {
                "name": name,
                "kind": "bytes",
                "spec": "hex:" + data.hex(),
                "extra": extra or [],
                "expect_bytes": data,
                "zx_content": bytes(data),
                "zx_kwargs": {},
                "text": None,
            }
        )

    text_case("ascii/single", "A")
    text_case("ascii/hello", "HELLO-123")
    text_case("ascii/hello-world", "Hello World! 123 #?")
    text_case("ascii/url", "https://moonbitlang.com/docs/aztec?x=1")
    text_case("ascii/json", '{"a":1,"b":[2,3],"c":"x"}')
    text_case("ascii/punct", "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~")
    text_case("ascii/crlf", "line1\r\nline2\r\n")
    text_case("ascii/digit-pairs", "12, 34. 56: 78")
    text_case("unicode/cjk", "你好，世界")
    text_case("unicode/emoji", "Hi 😀!")
    text_case("unicode/mixed", "café — 42 €, 日本語, Привет")
    text_case("ecc/min", "The quick brown fox", ["--ecc", "0"])
    text_case("ecc/10", "The quick brown fox", ["--ecc", "10"])
    text_case("ecc/50", "The quick brown fox", ["--ecc", "50"])
    text_case("layers/compact-2", "A" * 20, ["--layers", "-2"])
    text_case("layers/full-4", "A" * 100, ["--layers", "4"])
    text_case("layers/full-23", "B" * 1500, ["--layers", "23"])

    # Deterministic random ASCII payloads across the whole size ladder.
    for n in (6, 13, 27, 55, 120, 260, 520):
        s = "".join(rng.choice(string.ascii_letters + string.digits + " .,:-/") for _ in range(n))
        text_case("random/ascii-%d" % n, s)

    # Binary payloads (zxing-cpp marks them with ECI 899; our encoder writes
    # them raw, and zxing-cpp still reads them as 8-bit content).
    bytes_case("bytes/highlow", bytes([0, 1, 2, 65, 66, 127, 128, 255]))
    bytes_case("bytes/all-256", bytes(range(256)))
    bytes_case("bytes/random-300", bytes(rng.randrange(256) for _ in range(300)))

    # GS1: our CLI enters FNC1 mode with --gs1; zxing-cpp expects an AI
    # expression such as (01)... and sets content_type GS1.
    gs1_digits = "0101234567890128"
    cases.append(
        {
            "name": "gs1/ai01",
            "kind": "gs1",
            "spec": "text:" + gs1_digits,
            "extra": ["--gs1"],
            "expect_bytes": gs1_digits.encode("ascii"),  # zxing reports payload bytes
            "our_bytes": b"\x1d" + gs1_digits.encode("ascii"),  # our decoder reports FNC1 as 0x1D
            "zx_content": "(01)01234567890128",
            "zx_kwargs": {"gs1": True},
            "text": None,
        }
    )
    return cases


def main():
    global CMD
    ap = argparse.ArgumentParser()
    ap.add_argument("--report", help="write a JSON report to this path")
    args = ap.parse_args()
    CMD = js_entry()
    cases = make_cases()
    failures = []
    ident = 0
    same_size = 0
    ident_eligible = 0
    a_ok = b_ok = 0
    text_ok = text_eligible = 0
    mirror_ok = mirror_total = 0
    sym_ok = sym_total = 0
    inv_ok = inv_total = 0
    cap_ok = cap_total = 0

    for case in cases:
        name = case["name"]
        zx_sym = None
        # ---- A: ours -> zxing-cpp ------------------------------------------
        try:
            rows = our_encode_rows(case["spec"], case["extra"])
            img = rows_to_numpy(rows)
            res = zxingcpp.read_barcodes(img, is_pure=True)
            got = res[0].bytes if res else None
            zx_sym = res[0].symbology_identifier if res else None
            if not res or got != case["expect_bytes"]:
                failures.append(
                    "%s: zxing-cpp could not read our symbol (got %r, want %r)"
                    % (name, got, case["expect_bytes"])
                )
            elif case["kind"] == "gs1" and res[0].content_type != zxingcpp.ContentType.GS1:
                failures.append("%s: zxing-cpp did not classify GS1" % name)
            else:
                a_ok += 1
        except Exception as e:
            failures.append("%s: direction A crashed: %s" % (name, e))
            rows = None

        # ---- B: zxing-cpp -> ours ------------------------------------------
        try:
            bc = zxingcpp.create_barcode(
                case["zx_content"], zxingcpp.BarcodeFormat.Aztec, **case["zx_kwargs"]
            )
            zrows = zx_rows(bc)
            fields = our_decode(zrows)
            want = case.get("our_bytes", case["expect_bytes"])
            if fields.get("ok") != "1":
                failures.append("%s: our decoder rejected zxing-cpp matrix: %s" % (name, fields))
            elif fields.get("bytes_hex") != want.hex():
                failures.append(
                    "%s: our decode bytes %s != %s"
                    % (name, fields.get("bytes_hex", "")[:60], want.hex()[:60])
                )
            else:
                b_ok += 1
                if case["kind"] == "text":
                    text_eligible += 1
                    if fields.get("text") == case["text"]:
                        text_ok += 1
                    else:
                        failures.append(
                            "%s: decoded text %r != %r" % (name, fields.get("text"), case["text"])
                        )
        except Exception as e:
            failures.append("%s: direction B crashed: %s" % (name, e))
            zrows = None

        # ---- E: symbology identifier agreement with zxing-cpp -------------
        if rows is not None:
            sym_total += 1
            try:
                fields = our_decode(rows)
                if zx_sym is not None and fields.get("symbology") == zx_sym:
                    sym_ok += 1
                else:
                    failures.append(
                        "%s: symbology %r != zxing-cpp %r"
                        % (name, fields.get("symbology"), zx_sym)
                    )
            except Exception as e:
                failures.append("%s: symbology check crashed: %s" % (name, e))

        # ---- F: reflectance reversal (clause 4.2 a, inherent) -------------
        inv_total += 1
        if rows is None:
            failures.append("%s: inverted check skipped (encode failed)" % name)
        else:
            try:
                irows = [r.replace("#", "X").replace(".", "#").replace("X", ".") for r in rows]
                fields = our_decode(irows)
                want_ours = case.get("our_bytes", case["expect_bytes"])
                ours_ok = (
                    fields.get("ok") == "1"
                    and fields.get("inverted") == "true"
                    and fields.get("mirrored") == "false"
                    and fields.get("bytes_hex") == want_ours.hex()
                )
                if not ours_ok:
                    failures.append("%s: our decoder misread inverted matrix: %s" % (name, fields))
                # White quiet zone around the inverted symbol; zxing-cpp's
                # general reader (is_pure=False) autodiscriminates polarity,
                # unlike pure-symbol mode (is_pure=True).
                res_inv = zxingcpp.read_barcodes(rows_to_numpy(irows, border=4), is_pure=False)
                zx_inv_ok = bool(res_inv) and res_inv[0].bytes == case["expect_bytes"]
                if not zx_inv_ok:
                    failures.append("%s: zxing-cpp could not read inverted rendering" % name)
                if ours_ok and zx_inv_ok:
                    inv_ok += 1
            except Exception as e:
                failures.append("%s: inverted check crashed: %s" % (name, e))

        # ---- C: module-for-module identity --------------------------------
        if (
            rows is not None
            and zrows is not None
            and case["kind"] in ("text", "gs1")
            and not case["extra"]
        ):
            ident_eligible += 1
            if len(rows) == len(zrows):
                same_size += 1
            if rows == zrows:
                ident += 1

    # ---- D: inherent mirror-image recognition (clause 4.2 b) ------------
    for spec, expect in (
        ("text:HELLO-123", "HELLO-123"),
        ("text:Hello World! 123 #?", "Hello World! 123 #?"),
    ):
        mirror_total += 1
        try:
            mrows = [r[::-1] for r in our_encode_rows(spec)]
            fields = our_decode(mrows)
            ours_ok = (
                fields.get("ok") == "1"
                and fields.get("mirrored") == "true"
                and fields.get("inverted") == "false"
                and fields.get("rotated") == "0"
                and fields.get("text") == expect
            )
            if not ours_ok:
                failures.append("%s: our decoder did not recognise mirrored matrix: %s" % (spec[:24], fields))
            res = zxingcpp.read_barcodes(rows_to_numpy(mrows), is_pure=True)
            zx_ok = bool(res) and res[0].bytes == expect.encode("utf-8")
            if not zx_ok:
                failures.append("%s: zxing-cpp could not read mirrored rendering" % spec[:24])
            if ours_ok and zx_ok:
                mirror_ok += 1
        except Exception as e:
            failures.append("%s: mirror check crashed: %s" % (spec[:24], e))

    # ---- G: full-32 / ISO 4.1 d) capacity boundaries -----------------------
    cap_rng = random.Random(20261224)
    big2200 = bytes(range(256)) * 8 + bytes(range(152))
    cap1914 = bytes(cap_rng.randrange(256) for _ in range(1914))
    for label, data, extra in (
        ("2200B-ecc0-full32", big2200, ["--ecc", "0", "--layers", "32"]),
        ("1914B-ecc23-auto", cap1914, ["--ecc", "23"]),
    ):
        cap_total += 1
        try:
            rows = our_encode_rows("hex:" + data.hex(), extra)
            fields = our_decode(rows)
            ours_ok = (
                fields.get("ok") == "1"
                and fields.get("layers") == "32"
                and len(rows) == 151
                and fields.get("bytes_hex") == data.hex()
            )
            if not ours_ok:
                failures.append("%s: our full-32 encode/decode failed: size=%d fields=%s" % (label, len(rows), fields))
            zres = zxingcpp.read_barcodes(rows_to_numpy(rows, border=4), is_pure=False)
            zx_ok = bool(zres) and zres[0].bytes == data
            if not zx_ok:
                failures.append("%s: zxing-cpp did not read back full-32 payload" % label)
            if ours_ok and zx_ok:
                cap_ok += 1
        except Exception as e:
            failures.append("%s: capacity check crashed: %s" % (label, e))

    print("moonbit-aztec x zxing-cpp differential check")
    print("  A. ours -> zxing-cpp : %d/%d payloads read back identically" % (a_ok, len(cases)))
    print("  B. zxing-cpp -> ours : %d/%d matrices decoded identically" % (b_ok, len(cases)))
    print("     text comparisons  : %d/%d exact" % (text_ok, text_eligible))
    print("  C. bit-identical matrices (default options, text cases): %d/%d" % (ident, ident_eligible))
    print("     same symbol size                                   : %d/%d" % (same_size, ident_eligible))
    print("  D. mirrored matrices recognised by both readers       : %d/%d" % (mirror_ok, mirror_total))
    print("  E. symbology identifier matches zxing-cpp             : %d/%d" % (sym_ok, sym_total))
    print("  F. inverted matrices recognised by both readers       : %d/%d (zxing is_pure=False)" % (inv_ok, inv_total))
    print("  G. full-32 capacity boundaries read by both readers   : %d/%d (151x151)" % (cap_ok, cap_total))
    if failures:
        print("\nFAILURES (%d):" % len(failures))
        for f in failures:
            print("  -", f)
    report = {
        "zxing_cpp_version": ZXING_CPP_VERSION,
        "cases": len(cases),
        "ours_to_zxing": {"ok": a_ok, "total": len(cases)},
        "zxing_to_ours": {"ok": b_ok, "total": len(cases)},
        "text_exact": {"ok": text_ok, "total": text_eligible},
        "bit_identical": {"ok": ident, "total": ident_eligible},
        "same_symbol_size": {"ok": same_size, "total": ident_eligible},
        "mirror_recognition": {"ok": mirror_ok, "total": mirror_total},
        "symbology_identifier": {"ok": sym_ok, "total": sym_total},
        "inverted_recognition": {"ok": inv_ok, "total": inv_total},
        "capacity_boundary": {"ok": cap_ok, "total": cap_total},
        "failures": failures,
    }
    if args.report:
        os.makedirs(os.path.dirname(os.path.abspath(args.report)), exist_ok=True)
        with open(args.report, "w", encoding="utf-8") as fh:
            json.dump(report, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
    if failures:
        sys.exit(1)


if __name__ == "__main__":
    main()
