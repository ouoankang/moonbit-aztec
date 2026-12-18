#!/usr/bin/env python3
"""Second implementation of Aztec Reed-Solomon parity vectors, in Python.

This is a deliberately separate ~45-line code path written in another language
for the same repository. It guards against an implementation agreeing with
itself (e.g. a wrong generator polynomial in both encoder and unit tests), but
it is first-party code, not a third-party oracle: external evidence comes from
the zxing-cpp differential run in scripts/verify_zxing.py.

With --check it also verifies that every vector it prints is pinned verbatim in
src/aztec/rs_wbtest.mbt, so CI catches drift between the two.

Decoding is not implemented here; the MoonBit tests cover correction by
injecting deterministic errors up to floor(ec/2).

Usage:
    python scripts/rs_reference.py [--check]
"""

import os
import sys

POLY = {4: 0x13, 6: 0x43, 8: 0x12D, 10: 0x409, 12: 0x1069}


class Field:
    def __init__(self, w):
        self.w = w
        self.size = 1 << w
        self.order = self.size - 1
        self.exp = [0] * (2 * self.size)
        self.log = [0] * self.size
        x = 1
        for i in range(self.order):
            self.exp[i] = x
            self.log[x] = i
            x <<= 1
            if x & self.size:
                x ^= POLY[w]
        for i in range(self.order, 2 * self.size):
            self.exp[i] = self.exp[i - self.order]

    def mul(self, a, b):
        if a == 0 or b == 0:
            return 0
        return self.exp[self.log[a] + self.log[b]]

    def alpha(self, p):
        return self.exp[p % self.order]


def rs_encode(field, data, ec):
    # g(x) = prod_{i=1..ec} (x + alpha^i), accumulated ascending.
    g = [1]
    for i in range(1, ec + 1):
        root = field.alpha(i)
        nxt = [0] * (len(g) + 1)
        for j, v in enumerate(g):
            nxt[j] ^= field.mul(v, root)
            nxt[j + 1] ^= v
        g = nxt
    g = g[::-1]  # descending for synthetic division
    work = list(data) + [0] * ec
    for i in range(len(data)):
        coef = work[i]
        if coef:
            for j in range(1, ec + 1):
                work[i + j] ^= field.mul(coef, g[j])
    return list(data) + work[len(data) :]


def main():
    cases = [(4, [1, 2, 3], 5), (6, [1, 2, 3], 5), (8, [1, 2, 3], 5), (10, [1, 2, 3], 5),
             (12, [1, 2, 3], 5), (8, [31, 0, 255, 17, 200], 10)]
    vectors = []
    for w, data, ec in cases:
        vec = rs_encode(Field(w), data, ec)
        print("w=%d ec=%d -> %s" % (w, ec, vec))
        vectors.append(str(vec))
    if "--check" in sys.argv[1:]:
        here = os.path.dirname(os.path.abspath(__file__))
        test_path = os.path.join(here, "..", "src", "aztec", "rs_wbtest.mbt")
        with open(test_path, encoding="utf-8") as fh:
            test_src = fh.read()
        missing = [v for v in vectors if v not in test_src]
        if missing:
            print("MISMATCH: vectors not pinned in rs_wbtest.mbt: %s" % missing)
            sys.exit(1)
        print("check: all %d vectors are pinned in src/aztec/rs_wbtest.mbt" % len(vectors))


if __name__ == "__main__":
    main()
