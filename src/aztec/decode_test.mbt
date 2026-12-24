// Decoder tests: golden symbols, rotations, error correction, rejection.

///|
const ZX_HELLO : String =
  #|..####........#
  #|.#....##..#.#.#
  #|..##....#...##.
  #|#.###########.#
  #|.#.#.......#...
  #|#..#.#####.#.##
  #|.#.#.#...#.####
  #|#.##.#.#.#.##..
  #|#.##.#...#.##..
  #|####.#####.#.#.
  #|.#.#.......##..
  #|#..###########.
  #|.....#.#..#...#
  #|..##..##.#...##
  #|.....###..##..#

///|
const ZX_HELLO_2 : String =
  #|.#...####.##....#..
  #|...###.###..##.....
  #|##.....#.##..####.#
  #|##.#.##.#.##..#....
  #|..#.##.#.#..#.#...#
  #|..###############.#
  #|###..#.......##.#..
  #|..####.#####.#.##.#
  #|##.#.#.#...#.#..#.#
  #|.#.#.#.#.#.#.##.##.
  #|.#####.#...#.#.#..#
  #|#.##.#.#####.#..#..
  #|####.#.......##....
  #|.....##########.###
  #|..##....##.#...####
  #|.....##....###..#.#
  #|...#.##..#.###.###.
  #|##.#.#...#.##....#.
  #|##.#....#.##..##...

///|
fn rows_of(text : String) -> Array[String] {
  text.split("\n").collect().map(fn(s) { s.to_owned() })
}

///|
fn matrix_of_rows(
  rows : Array[String],
) -> @aztec.Matrix raise @aztec.AztecError {
  @aztec.Matrix::from_ascii(rows.join("\n"))
}

///|
fn rotate_cw(rows : Array[String]) -> Array[String] {
  let n = rows.length()
  let chars : Array[Array[Char]] = rows.map(fn(r) { r.to_array() })
  let out : Array[String] = []
  for y = 0; y < n; y = y + 1 {
    let line : Array[Char] = []
    for x = 0; x < n; x = x + 1 {
      line.push(chars[n - 1 - x][y])
    }
    out.push(String::from_array(line))
  }
  out
}

///|
fn flip_cells(
  rows : Array[String],
  cells : Array[(Int32, Int32)],
) -> Array[String] {
  let grid : Array[Array[Char]] = rows.map(fn(r) { r.to_array() })
  for i = 0; i < cells.length(); i = i + 1 {
    let (x, y) = cells[i]
    grid[y][x] = if grid[y][x] == '#' { '.' } else { '#' }
  }
  grid.map(fn(line) { String::from_array(line) })
}

///|
test "decode/zxing-cpp golden matrices" {
  let m = try! @aztec.Matrix::from_ascii(ZX_HELLO)
  let res = try! @aztec.decode(m)
  assert_true(res.compact())
  assert_eq(res.layers(), 1)
  assert_eq(res.code_words(), 9)
  assert_eq(res.rotations(), 0)
  assert_false(res.mirrored())
  assert_false(res.inverted())
  assert_eq(res.corrected_errors(), 0)
  assert_eq(res.text(), "HELLO-123")
  assert_eq(res.bytes(), b"HELLO-123")
  assert_eq(res.eci_summary(), "default")
  assert_eq(res.symbology_identifier(), "]z0")
  let m2 = try! @aztec.Matrix::from_ascii(ZX_HELLO_2)
  let res2 = try! @aztec.decode(m2)
  assert_true(res2.compact())
  assert_eq(res2.layers(), 2)
  assert_false(res2.mirrored())
  assert_false(res2.inverted())
  assert_eq(res2.text(), "Hello World! 123 #?")
  assert_eq(res2.symbology_identifier(), "]z0")
}

///|
fn mirror_rows(rows : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for y = 0; y < rows.length(); y = y + 1 {
    let cs = rows[y].to_array()
    let rev : Array[Char] = []
    for x = 0; x < cs.length(); x = x + 1 {
      rev.push(cs[cs.length() - 1 - x])
    }
    out.push(String::from_array(rev))
  }
  out
}

///|
fn invert_rows(rows : Array[String]) -> Array[String] {
  rows.map(fn(row) {
    let cs = row.to_array()
    for x = 0; x < cs.length(); x = x + 1 {
      cs[x] = if cs[x] == '#' { '.' } else { '#' }
    }
    String::from_array(cs)
  })
}

///|
test "decode/recognises mirrored matrices in all four rotations" {
  // ISO/IEC 24778:2024 clause 4.2 b): mirror images are inherent. Observed =
  // mirror(rotate_cw^k(base)); the decoder reflects first, then applies the
  // same rotation correction as an unmirrored symbol.
  let base = rows_of(ZX_HELLO)
  let expected_rot = [0, 3, 2, 1]
  let mut rotated = base
  for k = 0; k < 4; k = k + 1 {
    let res = try! @aztec.decode(try! matrix_of_rows(mirror_rows(rotated)))
    assert_eq(res.text(), "HELLO-123", msg="k=\{k}")
    assert_true(res.mirrored(), msg="k=\{k}")
    assert_false(res.inverted(), msg="k=\{k}")
    assert_eq(res.rotations(), expected_rot[k], msg="k=\{k}")
    assert_eq(res.corrected_errors(), 0, msg="k=\{k}")
    rotated = rotate_cw(rotated)
  }
  // The other order (mirror first, then rotate clockwise) matches with the
  // rotation count equal to the number of clockwise turns applied.
  let mut rotated = mirror_rows(base)
  for k = 0; k < 4; k = k + 1 {
    let res = try! @aztec.decode(try! matrix_of_rows(rotated))
    assert_eq(res.text(), "HELLO-123", msg="rot-mirror k=\{k}")
    assert_true(res.mirrored(), msg="rot-mirror k=\{k}")
    assert_eq(res.rotations(), k, msg="rot-mirror k=\{k}")
    rotated = rotate_cw(rotated)
  }
}

///|
test "decode/recognises reflectance-reversed matrices in every orientation" {
  // ISO/IEC 24778:2024 clause 4.2 a): reflectance reversal is inherent.
  // Exercise all 16 combinations: polarity (normal/inverted) x mirror (no/yes)
  // x 90-degree rotations, built as mirror(rotate^k(base)) with optional
  // inversion.
  let base = rows_of(ZX_HELLO)
  let expected_rot = [0, 3, 2, 1]
  for inv = 0; inv < 2; inv = inv + 1 {
    for mir = 0; mir < 2; mir = mir + 1 {
      let mut rotated = base
      for k = 0; k < 4; k = k + 1 {
        let mut rows = if mir == 1 { mirror_rows(rotated) } else { rotated }
        if inv == 1 {
          rows = invert_rows(rows)
        }
        let res = try! @aztec.decode(try! matrix_of_rows(rows))
        let tag = "inv=\{inv} mir=\{mir} k=\{k}"
        assert_eq(res.text(), "HELLO-123", msg=tag)
        assert_eq(res.inverted(), inv == 1, msg=tag)
        assert_eq(res.mirrored(), mir == 1, msg=tag)
        assert_eq(res.rotations(), expected_rot[k], msg=tag)
        assert_eq(res.corrected_errors(), 0, msg=tag)
        rotated = rotate_cw(rotated)
      }
    }
  }
}

///|
test "decode/finds the symbol in all four rotations" {
  let base = rows_of(ZX_HELLO)
  let expected_rot = [0, 3, 2, 1]
  let mut rows = base
  for k = 0; k < 4; k = k + 1 {
    let res = try! @aztec.decode(try! matrix_of_rows(rows))
    assert_eq(res.text(), "HELLO-123", msg="k=\{k}")
    assert_false(res.mirrored(), msg="k=\{k}")
    assert_false(res.inverted(), msg="k=\{k}")
    assert_eq(res.rotations(), expected_rot[k], msg="k=\{k}")
    rows = rotate_cw(rows)
  }
}

///|
test "decode/corrects flipped payload modules" {
  let base = rows_of(ZX_HELLO)
  // The four corners are data modules of the outermost ring (one of them sits
  // in the leading pad bits, which is why 4 flips cost 3 corrections).
  let flipped = flip_cells(base, [(0, 0), (14, 0), (0, 14), (14, 14)])
  let res = try! @aztec.decode(try! matrix_of_rows(flipped))
  assert_eq(res.text(), "HELLO-123")
  assert_eq(res.corrected_errors(), 3)
  // Two flips: one lands in a codeword, one in the pad bits.
  let flipped2 = flip_cells(base, [(0, 0), (14, 0)])
  let res2 = try! @aztec.decode(try! matrix_of_rows(flipped2))
  assert_eq(res2.text(), "HELLO-123")
  assert_eq(res2.corrected_errors(), 1)
}

///|
test "decode/rejects matrices that are not readable Aztec symbols" {
  // 14x14 is square, so from_ascii accepts it; decode must reject the even
  // side length since an Aztec symbol always has an odd side.
  let rows14 : Array[String] = []
  for _i = 0; _i < 14; _i = _i + 1 {
    rows14.push(".".repeat(14))
  }
  let mut even = false
  try @aztec.decode(try! matrix_of_rows(rows14)) catch {
    _ => even = true
  } noraise {
    _ => ()
  }
  assert_true(even)
  // 11x11 is the Rune size; the optional Rune symbology is not supported,
  // so a plain 11x11 all-light matrix must be rejected as an Aztec symbol.
  let rows11 : Array[String] = []
  for _i = 0; _i < 11; _i = _i + 1 {
    rows11.push(".".repeat(11))
  }
  let mut eleven = false
  try @aztec.decode(try! matrix_of_rows(rows11)) catch {
    _ => eleven = true
  } noraise {
    _ => ()
  }
  assert_true(eleven)
  // 13x13 is odd but too small for either format; must reject, not crash.
  let rows13 : Array[String] = []
  for _i = 0; _i < 13; _i = _i + 1 {
    rows13.push(".".repeat(13))
  }
  let mut thirteen = false
  try @aztec.decode(try! matrix_of_rows(rows13)) catch {
    _ => thirteen = true
  } noraise {
    _ => ()
  }
  assert_true(thirteen)
  let all_dark : Array[String] = []
  for _i = 0; _i < 15; _i = _i + 1 {
    all_dark.push("#".repeat(15))
  }
  let mut dark_rejected = false
  try @aztec.decode(try! matrix_of_rows(all_dark)) catch {
    _ => dark_rejected = true
  } noraise {
    _ => ()
  }
  assert_true(dark_rejected)
  // Corrupting the mode-message ring beyond repair must fail loudly.
  let base = rows_of(ZX_HELLO)
  let broken = flip_cells(base, [
    (4, 2),
    (5, 2),
    (6, 2),
    (12, 4),
    (12, 5),
    (12, 6),
  ])
  let mut mode_failed = false
  try @aztec.decode(try! matrix_of_rows(broken)) catch {
    _ => mode_failed = true
  } noraise {
    _ => ()
  }
  assert_true(mode_failed)
}

///|
test "matrix/ascii round trip, borders and equality" {
  let m = try! @aztec.Matrix::from_ascii(ZX_HELLO)
  let text = m.to_ascii(0)
  assert_eq(text, ZX_HELLO)
  let back = try! @aztec.Matrix::from_ascii(text)
  assert_true(m.equals(back))
  assert_true(m.same(back))
  assert_eq(m.size(), 15)
  assert_true(m.get(0, 0) == false)
  assert_true(m.get(2, 0) == true)
  // ASCII formats other than #/. are accepted too.
  let dotted = try! @aztec.Matrix::from_ascii("1.1\n.1.\n1.1\n")
  assert_eq(dotted.size(), 3)
  assert_true(dotted.get(0, 0))
  assert_true(dotted.get(1, 0) == false)
  // Non-square text is rejected.
  let mut rejected = false
  try @aztec.Matrix::from_ascii("#.\n#\n") catch {
    _ => rejected = true
  } noraise {
    _ => ()
  }
  assert_true(rejected)
  let mut out_of_range = false
  try m.get(15, 0) catch {
    _ => out_of_range = true
  } noraise {
    _ => ()
  }
  assert_true(out_of_range)
}

///|
test "decode/error messages are informative" {
  let mut msg = ""
  try @aztec.encode(b"") catch {
    e => msg = @aztec.error_message(e)
  } noraise {
    _ => ()
  }
  assert_true(msg.contains("data"))
  let base = rows_of(ZX_HELLO)
  let broken = flip_cells(base, [
    (4, 2),
    (5, 2),
    (6, 2),
    (12, 4),
    (12, 5),
    (12, 6),
  ])
  let mut msg2 = ""
  try @aztec.decode(try! matrix_of_rows(broken)) catch {
    e => msg2 = @aztec.error_message(e)
  } noraise {
    _ => ()
  }
  assert_true(msg2.length() > 0)
}

///|
test "matrix/from_ascii rejects surrogates, spaces and unknown chars without panic" {
  fn check_rejected(text : String, label : String) raise {
    let mut msg = ""
    try @aztec.Matrix::from_ascii(text) catch {
      e => msg = @aztec.error_message(e)
    } noraise {
      _ => ()
    }
    assert_true(
      msg.has_prefix("invalid symbol:"),
      msg="expected InvalidSymbolFormat for \{label}, got \{msg}",
    )
  }

  // Surrogate pairs: UTF-16 length is 2 per emoji while to_array() yields 1
  // Char. Used to panic at matrix row[x] outside AztecError.
  check_rejected("😀\n😀", "emoji two rows")
  check_rejected("😀", "single emoji 1x1")
  check_rejected("😀😀\n.😀.", "mixed surrogate and dot")
  // Spaces inside rows are not stripped and not accepted as light modules.
  check_rejected(
    " #             \n" + "               \n".repeat(13) + "              #",
    "leading space",
  )
  check_rejected(
    "               \n".repeat(14) + "#             ",
    "trailing space",
  )
  // Unknown characters must not silently become light modules.
  check_rejected("#?\n??", "question mark")
  check_rejected("中#\n#.", "CJK char")
  check_rejected("", "empty input")
  check_rejected("\n\n", "blank lines only")

  // Supported forms still parse: CRLF, blank outer lines, x/X/1/0.
  let m = try! @aztec.Matrix::from_ascii("\n\r\nX0\r\n1x\n\n")
  assert_eq(m.size(), 2)
  assert_true(m.get(0, 0))
  assert_true(m.get(1, 1))
  assert_true(m.get(1, 0) == false)
}

///|
test "matrix/render clamps extreme border and scale without Int32 overflow" {
  let tiny = try! @aztec.Matrix::from_ascii("1.\n.1\n")
  assert_eq(tiny.to_ascii(2147483647), tiny.to_ascii(1024))
  assert_eq(tiny.to_ascii(-2147483648), tiny.to_ascii(0))
  let svg = tiny.to_svg(2147483647, 2147483647)
  assert_true(
    svg.has_prefix(
      "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 2050 2050\" width=\"2050000\" height=\"2050000\"",
    ),
  )
}
