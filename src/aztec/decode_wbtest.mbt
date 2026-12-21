// Whitebox checks for decoder helpers that are not reachable through a full
// symbol alone (notably the clause 16.4 symbology identifier modifiers).

///|
test "decode/symbology identifier modifiers follow clause 16.4" {
  // GS1: FNC1 is the first transmitted byte.
  assert_eq(symbology_identifier(b"\x1d0101", [0]), "]z1")
  // AIM: FNC1 after a 1-letter or 2-digit application indicator.
  assert_eq(symbology_identifier(b"A\x1dB", [1]), "]z2")
  assert_eq(symbology_identifier(b"12\x1dX", [2]), "]z2")
  // No FNC1, or a literal 29 byte that did not come from FLG(0).
  assert_eq(symbology_identifier(b"AB", []), "]z0")
  assert_eq(symbology_identifier(b"\x1dA", []), "]z0")
  // FNC1 in a non-indicator position does not change the modifier.
  assert_eq(symbology_identifier(b"1A\x1d", [2]), "]z0")
  assert_eq(symbology_identifier(b"ABC\x1dD", [3]), "]z0")
  // Leading FNC1 wins even when another FNC1 follows.
  assert_eq(symbology_identifier(b"\x1dA\x1dB", [0, 2]), "]z1")
}
