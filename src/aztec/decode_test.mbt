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
  assert_eq(res.corrected_errors(), 0)
  assert_eq(res.text(), "HELLO-123")
  assert_eq(res.bytes(), b"HELLO-123")
  assert_eq(res.eci_summary(), "default")
  let m2 = try! @aztec.Matrix::from_ascii(ZX_HELLO_2)
  let res2 = try! @aztec.decode(m2)
  assert_true(res2.compact())
  assert_eq(res2.layers(), 2)
  assert_eq(res2.text(), "Hello World! 123 #?")
}

///|
test "decode/finds the symbol in all four rotations" {
  let base = rows_of(ZX_HELLO)
  let expected_rot = [0, 3, 2, 1]
  let mut rows = base
  for k = 0; k < 4; k = k + 1 {
    let res = try! @aztec.decode(try! matrix_of_rows(rows))
    assert_eq(res.text(), "HELLO-123", msg="k=\{k}")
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
  // A 14x14 matrix is actually refused by from_ascii only if non-square rows
  // are malformed; build the all-light 14x14 properly here.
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
