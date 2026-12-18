// Reed-Solomon over the five Aztec fields.
//
// The parity vectors are computed by an independent Python implementation of
// systematic RS (see scripts/rs_reference.py) so a broken generator polynomial
// cannot agree with itself. The recovery tests corrupt encoded blocks with a
// deterministic LCG and demand exact reconstruction up to the unique-decoding
// radius.

///|
test "rs/parity matches independent reference for every word size" {
  let cases : Array[(Int32, Array[Int32], Int32, Array[Int32])] = [
    (4, [1, 2, 3], 5, [1, 2, 3, 13, 11, 15, 12, 11]),
    (6, [1, 2, 3], 5, [1, 2, 3, 54, 31, 27, 22, 42]),
    (8, [1, 2, 3], 5, [1, 2, 3, 53, 46, 95, 0, 75]),
    (10, [1, 2, 3], 5, [1, 2, 3, 781, 14, 843, 606, 302]),
    (12, [1, 2, 3], 5, [1, 2, 3, 3079, 3895, 3865, 2432, 1517]),
    (
      8,
      [31, 0, 255, 17, 200],
      10,
      [31, 0, 255, 17, 200, 109, 49, 149, 137, 235, 203, 18, 64, 148, 94],
    ),
  ]
  for i = 0; i < cases.length(); i = i + 1 {
    let (word_size, data, ec, expected) = cases[i]
    let field = try! field_new(word_size)
    let got = try! rs_encode(data, ec, field)
    assert_eq(got, expected, msg="word_size=\{word_size}")
  }
}

///|
/// Pseudo-random message of `n` words in 0..<limit.
fn random_words(n : Int32, limit : Int32, seed : Int32) -> Array[Int32] {
  let out = Array::make(n, 0)
  let mut state = seed
  for i = 0; i < n; i = i + 1 {
    state = (state * 25173 + 13849) % 65521
    out[i] = state % limit
  }
  out
}

///|
/// Copies `words` and flips `errors` distinct positions by a nonzero delta.
fn flip_symbols(
  words : Array[Int32],
  errors : Int32,
  limit : Int32,
  seed : Int32,
) -> Array[Int32] {
  let out = words.copy()
  let used = Array::make(words.length(), false)
  let mut state = seed
  let mut done = 0
  while done < errors {
    state = (state * 25173 + 13849) % 65521
    let p = state % words.length()
    if !used[p] {
      used[p] = true
      state = (state * 25173 + 13849) % 65521
      let delta = state % (limit - 1) + 1
      out[p] = out[p] ^ delta
      done = done + 1
    }
  }
  out
}

///|
test "rs/corrects up to floor(ec/2) symbol errors across all word sizes" {
  let cases : Array[(Int32, Int32, Int32)] = [
    (4, 5, 2),
    (6, 7, 3),
    (8, 10, 5),
    (10, 16, 8),
    (12, 24, 12),
  ]
  for ci = 0; ci < cases.length(); ci = ci + 1 {
    let (word_size, ec, max_errors) = cases[ci]
    let field = try! field_new(word_size)
    let limit = field.size
    for errors = 0; errors <= max_errors; errors = errors + 1 {
      for seed = 1; seed <= 6; seed = seed + 1 {
        let n = 9 + ci * 4
        let data = random_words(n, limit, seed * 31 + errors)
        let codeword = try! rs_encode(data, ec, field)
        let corrupted = flip_symbols(
          codeword,
          errors,
          limit,
          seed * 101 + errors * 17,
        )
        let (decoded, corrected) = try! rs_decode(corrupted, ec, field)
        assert_eq(
          decoded,
          codeword,
          msg="w=\{word_size} errors=\{errors} seed=\{seed}",
        )
        assert_eq(
          corrected,
          errors,
          msg="w=\{word_size} errors=\{errors} seed=\{seed}",
        )
      }
    }
  }
}

///|
test "rs/rejects beyond the unique-decoding radius" {
  // Six errors with ec = 5 (t = 2) is outside the unique-decoding radius and
  // this particular corruption is far outside the covering radius too.
  let field = try! field_new(6)
  let base = [1, 5, 9, 17, 33, 55, 7, 21, 42, 60, 3, 11]
  let codeword = try! rs_encode(base, 5, field)
  let broken = flip_symbols(codeword, 6, field.size, 99)
  let mut failed = false
  try rs_decode(broken, 5, field) catch {
    UncorrectableError => failed = true
    _ => ()
  } noraise {
    _ => ()
  }
  assert_true(failed, msg="6 errors with t=2 must be rejected")
}
