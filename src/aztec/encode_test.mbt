// Encoder tests: golden symbols, sizing, options, and round trips.
//
// The two small golden matrices are byte-for-byte identical to the symbols
// zxing-cpp 3.2.2 produces for the same text (checked by
// scripts/verify_zxing.py). The two large ones are pinned by a fingerprint of
// their module rows for the same reason; they exercise full symbols with
// 10-bit (layer 9) and 12-bit (layer 23) codewords.

///|
fn fp_rows(text : String) -> Int32 {
  let mut h = 0
  for c in text {
    if c == '#' || c == '.' {
      h = (h * 131 + (if c == '#' { 1 } else { 0 })) % 65521
    }
  }
  h
}

///|
const GOLDEN_HELLO : String =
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
const GOLDEN_HELLO_2 : String =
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
test "encode/HELLO-123 matches zxing-cpp bit for bit" {
  let code = try! @aztec.encode_text("HELLO-123")
  assert_true(code.compact())
  assert_eq(code.layers(), 1)
  assert_eq(code.code_words(), 9)
  assert_eq(code.size(), 15)
  assert_eq(code.matrix().to_ascii(0), GOLDEN_HELLO)
}

///|
test "encode/Hello World! 123 #? matches zxing-cpp bit for bit" {
  let code = try! @aztec.encode_text("Hello World! 123 #?")
  assert_true(code.compact())
  assert_eq(code.layers(), 2)
  assert_eq(code.code_words(), 20)
  assert_eq(code.size(), 19)
  assert_eq(code.matrix().to_ascii(0), GOLDEN_HELLO_2)
}

///|
test "encode/full symbols with 10-bit and 12-bit codewords match zxing-cpp fingerprints" {
  let full9 = try! @aztec.encode_text("A".repeat(300))
  assert_false(full9.compact())
  assert_eq(full9.layers(), 9)
  assert_eq(full9.code_words(), 150)
  assert_eq(full9.size(), 53)
  assert_eq(fp_rows(full9.matrix().to_ascii(0)), 47740)
  let decoded9 = try! @aztec.decode(full9.matrix())
  assert_eq(decoded9.text(), "A".repeat(300))
  let full23 = try! @aztec.encode_text("A".repeat(1600))
  assert_false(full23.compact())
  assert_eq(full23.layers(), 23)
  assert_eq(full23.code_words(), 667)
  assert_eq(full23.size(), 113)
  assert_eq(fp_rows(full23.matrix().to_ascii(0)), 52816)
  let decoded23 = try! @aztec.decode(full23.matrix())
  assert_eq(decoded23.text(), "A".repeat(1600))
  assert_eq(decoded23.corrected_errors(), 0)
}

///|
test "encode/automatic sizing follows the compact then full ladder" {
  // (payload length in A's, compact, layers, words, size)
  let cases : Array[(Int32, Bool, Int32, Int32, Int32)] = [
    (1, true, 1, 1, 15),
    (10, true, 1, 9, 15),
    (20, true, 2, 17, 19),
    (30, true, 2, 25, 19),
    (40, true, 3, 25, 23),
    (55, true, 3, 35, 23),
    (70, true, 4, 44, 27),
    (85, true, 4, 54, 27),
    (100, false, 4, 63, 31),
    (150, false, 6, 94, 41),
    (200, false, 7, 125, 45),
    (300, false, 9, 150, 53),
    (400, false, 10, 200, 57),
    (600, false, 13, 300, 71),
  ]
  for i = 0; i < cases.length(); i = i + 1 {
    let (n, compact, layers, words, size) = cases[i]
    let code = try! @aztec.encode_text("A".repeat(n))
    assert_eq(code.compact(), compact, msg="n=\{n}")
    assert_eq(code.layers(), layers, msg="n=\{n}")
    assert_eq(code.code_words(), words, msg="n=\{n}")
    assert_eq(code.size(), size, msg="n=\{n}")
  }
}

///|
test "encode/explicit compact and full layer counts" {
  // Compact -1 .. -4 with payloads that fit, and full layers 1, 4, 8, 9, 22, 23.
  let compact_cases : Array[(Int32, String)] = [
    (-1, "HI"),
    (-2, "A".repeat(20)),
    (-3, "A".repeat(40)),
    (-4, "A".repeat(70)),
  ]
  for i = 0; i < compact_cases.length(); i = i + 1 {
    let (layers, payload) = compact_cases[i]
    let code = try! @aztec.encode_with(
      @utf8.encode(payload),
      @aztec.EncodeOptions::new().layers(layers),
    )
    assert_true(code.compact(), msg="layers=\{layers}")
    assert_eq(code.layers(), -layers)
    let decoded = try! @aztec.decode(code.matrix())
    assert_eq(decoded.text(), payload)
  }
  // Full layer 1 is legal even though the automatic ladder skips it.
  let f1 = try! @aztec.encode_with(
    @utf8.encode("HI"),
    @aztec.EncodeOptions::new().layers(1),
  )
  assert_false(f1.compact())
  assert_eq(f1.layers(), 1)
  assert_eq(f1.size(), 19)
  assert_eq((try! @aztec.decode(f1.matrix())).text(), "HI")
  // A full 23-layer symbol exercises the GF(4096) path with 12-bit words.
  let big = try! @aztec.encode_with(
    @utf8.encode("B".repeat(1500)),
    @aztec.EncodeOptions::new().layers(23),
  )
  assert_eq(big.layers(), 23)
  assert_eq((try! @aztec.decode(big.matrix())).text(), "B".repeat(1500))
}

///|
test "encode/rejects empty, oversized and out-of-range inputs" {
  let mut empty_rejected = false
  try @aztec.encode(b"") catch {
    _ => empty_rejected = true
  } noraise {
    _ => ()
  }
  assert_true(empty_rejected)
  let mut too_large = false
  try
    @aztec.encode_with(
      @utf8.encode("A".repeat(4000)),
      @aztec.EncodeOptions::new(),
    )
  catch {
    _ => too_large = true
  } noraise {
    _ => ()
  }
  assert_true(too_large)
  // 500 bytes cannot fit in a compact-1 symbol.
  let mut too_small_layer = false
  try
    @aztec.encode_with(
      @utf8.encode("A".repeat(500)),
      @aztec.EncodeOptions::new().layers(-1),
    )
  catch {
    _ => too_small_layer = true
  } noraise {
    _ => ()
  }
  assert_true(too_small_layer)
  let mut bad_layer = false
  try @aztec.encode_with(b"HI", @aztec.EncodeOptions::new().layers(33)) catch {
    _ => bad_layer = true
  } noraise {
    _ => ()
  }
  assert_true(bad_layer)
  let mut bad_ecc = false
  try
    @aztec.encode_with(b"HI", @aztec.EncodeOptions::new().min_ecc_percent(100))
  catch {
    _ => bad_ecc = true
  } noraise {
    _ => ()
  }
  assert_true(bad_ecc)
  let mut bad_eci = false
  try
    @aztec.encode_with(b"HI", @aztec.EncodeOptions::new().eci(1000000))
  catch {
    _ => bad_eci = true
  } noraise {
    _ => ()
  }
  assert_true(bad_eci)
  // Negative ECI values are not an alias for FNC1 in the public API; GS1 has
  // its own option.
  let mut neg_msg = ""
  try @aztec.encode_with(b"HI", @aztec.EncodeOptions::new().eci(-1)) catch {
    e => neg_msg = @aztec.error_message(e)
  } noraise {
    _ => ()
  }
  assert_true(neg_msg.contains("eci"))
}

///|
test "encode/round trips text across every mode and the special pairs" {
  let samples : Array[String] = [
    "A",
    "HELLO WORLD",
    "hello world",
    "1234567890",
    "Hello, World. How are you: fine?",
    "line1\r\nline2\r\n",
    "a:b, c. d",
    "tab\there\nnewline",
    "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~",
    "\u{0001}\u{0002}\u{001b}\u{001f}\u{007f}",
    "16 \u{00e9} 17",
    String::make(200, 'Z'),
  ]
  for i = 0; i < samples.length(); i = i + 1 {
    let s = samples[i]
    let code = try! @aztec.encode_text(s)
    let decoded = try! @aztec.decode(code.matrix())
    assert_eq(decoded.text(), s, msg="sample \{i}")
  }
}

///|
test "encode/round trips raw binary including NUL and high bytes" {
  let data : Array[Byte] = Array::make(256, (0).to_byte())
  for i = 0; i < 256; i = i + 2 {
    data[i] = i.to_byte()
    if i + 1 < 256 {
      data[i + 1] = (255 - i).to_byte()
    }
  }
  let bytes = Bytes::from_array(data)
  let code = try! @aztec.encode(bytes)
  let decoded = try! @aztec.decode(code.matrix())
  assert_eq(decoded.bytes(), bytes)
  assert_eq(decoded.eci_summary(), "default")
  // 0x00..0xff straight through, twice as long as the fold above.
  let all : Array[Byte] = []
  for i = 0; i < 256; i = i + 1 {
    all.push(i.to_byte())
  }
  let ordered = Bytes::from_array(all)
  let code2 = try! @aztec.encode(ordered)
  assert_eq((try! @aztec.decode(code2.matrix())).bytes(), ordered)
}

///|
test "encode/text gets ECI 26 only when non-ASCII" {
  let ascii = try! @aztec.encode_text("plain ASCII")
  let dec_ascii = try! @aztec.decode(ascii.matrix())
  assert_eq(dec_ascii.eci_summary(), "default")
  let utf8_code = try! @aztec.encode_text("你好，世界")
  let dec = try! @aztec.decode(utf8_code.matrix())
  assert_eq(dec.eci_summary(), "26")
  assert_eq(dec.text(), "你好，世界")
  assert_eq(dec.eci_values(), [26])
  // Explicit ECI option.
  let latin = try! @aztec.encode_with(
    @utf8.encode("caf\u{00e9}"),
    @aztec.EncodeOptions::new().eci(3),
  )
  let dec_latin = try! @aztec.decode(latin.matrix())
  assert_eq(dec_latin.eci_summary(), "3")
  assert_eq(dec_latin.bytes(), @utf8.encode("caf\u{00e9}"))
}

///|
test "encode/GS1 mode emits FNC1 before the payload" {
  let code = try! @aztec.encode_with(
    @utf8.encode("0101234567890128"),
    @aztec.EncodeOptions::new().gs1(),
  )
  let decoded = try! @aztec.decode(code.matrix())
  // FNC1 is reported as ASCII 29 (group separator) ahead of the data.
  assert_eq(decoded.bytes(), b"\x1d0101234567890128")
  assert_eq(decoded.text(), "\u{001d}0101234567890128")
  assert_eq(decoded.symbology_identifier(), "]z1")
}

///|
test "encode/ECC percentage changes the symbol but not the payload" {
  let text = "The quick brown fox jumps over the lazy dog"
  for pct = 0; pct <= 70; pct = pct + 10 {
    let code = try! @aztec.encode_with(
      @utf8.encode(text),
      @aztec.EncodeOptions::new().min_ecc_percent(pct),
    )
    let decoded = try! @aztec.decode(code.matrix())
    assert_eq(decoded.text(), text, msg="ecc=\{pct}")
  }
  // More ECC never makes the symbol smaller for this payload.
  let low = try! @aztec.encode_with(
    @utf8.encode(text),
    @aztec.EncodeOptions::new().min_ecc_percent(0),
  )
  let high = try! @aztec.encode_with(
    @utf8.encode(text),
    @aztec.EncodeOptions::new().min_ecc_percent(60),
  )
  assert_true(high.size() >= low.size())
}

///|
test "encode/ascii rendering honours the quiet zone" {
  let code = try! @aztec.encode_text("HELLO-123")
  let plain = code.matrix().to_ascii(0)
  let bordered = code.matrix().to_ascii(2)
  let rows = bordered.split("\n").collect()
  assert_eq(rows.length(), 19)
  assert_eq(rows[0].to_owned(), ".".repeat(19))
  assert_true(rows[2].has_prefix(".."))
  assert_true(rows[2].has_suffix(".."))
  assert_eq(plain.split("\n").collect().length(), 15)
}

///|
test "render/to_svg quotes attributes and places modules at the quiet-zone offset" {
  // 2x2 diagonal matrix, quiet zone 1, scale 2: total 4 modules -> 8 px.
  let tiny = try! @aztec.Matrix::from_ascii("1.\n.1\n")
  let expected = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 4 4\" width=\"8\" height=\"8\" shape-rendering=\"crispEdges\">\n<rect width=\"4\" height=\"4\" fill=\"#ffffff\"/>\n<path fill=\"#000000\" d=\"M1 1h1v1h-1zM2 2h1v1h-1z\"/>\n</svg>"
  assert_eq(tiny.to_svg(2, 1), expected)
  // A real symbol: 15 modules + 2*2 quiet zone = 19, scale 4 -> 76 px.
  let code = try! @aztec.encode_text("HELLO-123")
  let svg = code.matrix().to_svg(4, 2)
  assert_true(
    svg.has_prefix(
      "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 19 19\" width=\"76\" height=\"76\" shape-rendering=\"crispEdges\">\n",
    ),
  )
  assert_true(
    svg.contains("<rect width=\"19\" height=\"19\" fill=\"#ffffff\"/>"),
  )
  assert_true(svg.has_suffix("\"/>\n</svg>"))
}

///|
fn total_words_of(code : @aztec.AztecCode) -> Int32 {
  let layers = code.layers()
  let total_bits = if code.compact() {
    (88 + 16 * layers) * layers
  } else {
    (112 + 16 * layers) * layers
  }
  let word_size = if layers <= 2 {
    6
  } else if layers <= 8 {
    8
  } else if layers <= 22 {
    10
  } else {
    12
  }
  total_bits / word_size
}

///|
test "encode/enforces ISO minimum of 3 error-correction codewords" {
  // Compact-1 with ecc 0 used to accept 17 bytes with only 2 check words;
  // ISO/IEC 24778:2024 4.1 e) requires at least 3 check codewords.
  let mut forced_rejected = false
  try
    @aztec.encode_with(
      @utf8.encode("A".repeat(17)),
      @aztec.EncodeOptions::new().min_ecc_percent(0).layers(-1),
    )
  catch {
    _ => forced_rejected = true
  } noraise {
    _ => ()
  }
  assert_true(forced_rejected)
  // 16 bytes still fit compact-1 at ecc 0 and carry exactly 3 check words.
  let fits = try! @aztec.encode_with(
    @utf8.encode("A".repeat(16)),
    @aztec.EncodeOptions::new().min_ecc_percent(0).layers(-1),
  )
  assert_true(fits.compact())
  assert_eq(fits.layers(), 1)
  assert_eq(fits.code_words(), 14)
  assert_eq(total_words_of(fits) - fits.code_words(), 3)
  assert_eq((try! @aztec.decode(fits.matrix())).text(), "A".repeat(16))
  // Full 32-layer (151x151) remains reachable at ecc 0: 2200 bytes fit with
  // far more than 3 check words and round-trip through the decoder.
  let big : Array[Byte] = []
  for i = 0; i < 2200; i = i + 1 {
    big.push((i % 256).to_byte())
  }
  let big_bytes = Bytes::from_array(big)
  let big_code = try! @aztec.encode_with(
    big_bytes,
    @aztec.EncodeOptions::new().min_ecc_percent(0).layers(32),
  )
  assert_false(big_code.compact())
  assert_eq(big_code.layers(), 32)
  assert_eq(big_code.size(), 151)
  assert_true(total_words_of(big_code) - big_code.code_words() >= 3)
  let big_back = try! @aztec.decode(big_code.matrix())
  assert_eq(big_back.bytes(), big_bytes)
  assert_eq(big_back.layers(), 32)
  assert_eq(big_back.compact(), false)
  // Auto sizing keeps at least 3 check words across the whole percentage
  // range, including the standard's 5..95 bounds.
  let pcts : Array[Int32] = [0, 5, 23, 33, 50, 95, 99]
  for pi = 0; pi < pcts.length(); pi = pi + 1 {
    let pct = pcts[pi]
    for n = 1; n <= 40; n = n + 5 {
      let text = "A".repeat(n)
      let code = try! @aztec.encode_with(
        @utf8.encode(text),
        @aztec.EncodeOptions::new().min_ecc_percent(pct),
      )
      assert_true(
        total_words_of(code) - code.code_words() >= 3,
        msg="pct=\{pct} n=\{n}",
      )
      assert_eq(
        (try! @aztec.decode(code.matrix())).text(),
        text,
        msg="pct=\{pct} n=\{n}",
      )
    }
  }
}

///|
test "encode/standard 5..95 percent selection and recommended-level capacity" {
  // Every integer percentage in ISO/IEC 24778:2024 4.1 e) range 5..95 is
  // selectable and still yields at least 3 check codewords and round-trips.
  for pct in 5..<=95 {
    for text in ["HELLO-123", "abc 123: ".repeat(11)] {
      let code = try! @aztec.encode_with(
        @utf8.encode(text),
        @aztec.EncodeOptions::new().min_ecc_percent(pct),
      )
      assert_true(
        total_words_of(code) - code.code_words() >= 3,
        msg="pct=\{pct}",
      )
      assert_eq(
        (try! @aztec.decode(code.matrix())).text(),
        text,
        msg="pct=\{pct}",
      )
    }
  }
  // 4.1 d) largest-symbol reference point: 1914 bytes at 23% minimum ECC.
  let raw : Array[Byte] = []
  let mut s = 123
  for i = 0; i < 1914; i = i + 1 {
    s = (s * 73 + 41) % 9973
    raw.push((s % 256).to_byte())
  }
  let payload = Bytes::from_array(raw)
  let code = try! @aztec.encode_with(
    payload,
    @aztec.EncodeOptions::new().min_ecc_percent(23),
  )
  assert_eq(code.layers(), 32)
  assert_eq(code.size(), 151)
  assert_eq((try! @aztec.decode(code.matrix())).bytes(), payload)
}
