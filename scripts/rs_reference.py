#!/usr/bin/env python3
"""Independent reference for Aztec Reed-Solomon parity vectors.

This is deliberately a second, unrelated implementation (about 40 lines) used
to cross-check the MoonBit encoder's generator polynomial and synthetic
division. The numbers it prints are the ones hard-coded in
src/aztec/rs_wbtest.mbt. Decoding is not implemented here; the MoonBit tests
cover correction by injecting deterministic errors up to floor(ec/2).

Usage:
    python scripts/rs_reference.py
"""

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
    for w, data, ec in cases:
        print("w=%d ec=%d -> %s" % (w, ec, rs_encode(Field(w), data, ec)))


if __name__ == "__main__":
    main()
