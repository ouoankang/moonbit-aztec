// Aztec Code encoder: packed bits -> codewords -> mode message -> matrix.
//
// Pipeline (ISO/IEC 24778:2024, mirrored from ZXing's Aztec Encoder):
//
//   1. high-level encode        bytes -> variable-width mode stream (highlevel.mbt)
//   2. bit stuffing             mode stream -> codewords that avoid all-ones/all-zeros
//   3. choose size              smallest compact (1..4) or full (4..32) symbol that fits
//   4. Reed-Solomon             append check words in GF(2^w), w = 6/8/10/12
//   5. mode message             (layers, codeword count) protected in GF(16)
//   6. layout                   spiral data layers + bullseye + mode ring + reference grid
//
// The symbol carries `eccBits = bits * minECCPercent / 100 + 11` bits of error
// correction on top of the data, which is why the check-word count is a
// derived consequence of the symbol size rather than an input knob.

///|
/// Error correction minimum as a percentage of the high-level bit stream.
/// ISO/IEC 24778:2024 4.1 e) lets users select 5–95% (with at least 3 check
/// codewords) and recommends 23% of symbol capacity plus 3 codewords. Like
/// ZXing, this knob computes target ECC bits as `high_level_bits * pct / 100 + 11`
/// (and ZXing's default percentage is 33).
pub let default_ecc_percent : Int32 = 33

///|
/// Word size in bits for a given layer count (4 is the GF(16) mode message).
fn word_size_for_layers(layers : Int32) -> Int32 {
  if layers <= 0 {
    4
  } else if layers <= 2 {
    6
  } else if layers <= 8 {
    8
  } else if layers <= 22 {
    10
  } else {
    12
  }
}

///|
/// Total bit capacity of a symbol's data layers.
fn total_bits_in_layer(layers : Int32, compact : Bool) -> Int32 {
  ((if compact { 88 } else { 112 }) + 16 * layers) * layers
}

///|
/// Encoder knobs. `layers` uses the ZXing convention: 0 picks the smallest
/// symbol that fits, negative values request a compact symbol of `-layers`
/// layers, positive values request a full symbol of `layers` layers.
// Opaque options value configured through the fluent methods below.
#warnings("-pub_struct_all_private")
pub struct EncodeOptions {
  priv min_ecc_percent : Int32
  priv layers : Int32
  priv eci : Int32?
  priv fnc1 : Bool
}

///|
pub fn EncodeOptions::new() -> EncodeOptions {
  { min_ecc_percent: default_ecc_percent, layers: 0, eci: None, fnc1: false, }
}

///|
/// Sets the minimum percentage of error-correction bits relative to the
/// high-level bit stream. All standard values 5..95 are accepted (with at
/// least 3 check codewords enforced by the symbol builder); values 0..99 are
/// accepted for ZXing compatibility (0..4 and 96..99 are extensions beyond
/// ISO/IEC 24778:2024 4.1 e). Anything outside 0..99 is rejected.
pub fn EncodeOptions::min_ecc_percent(
  self : EncodeOptions,
  percent : Int32,
) -> EncodeOptions {
  { ..self, min_ecc_percent: percent, }
}

///|
/// Forces a symbol geometry: `-1..-4` compact, `1..32` full, `0` automatic.
pub fn EncodeOptions::layers(
  self : EncodeOptions,
  layers : Int32,
) -> EncodeOptions {
  { ..self, layers, }
}

///|
/// Emits an ECI designator with this value before the payload. The payload
/// bytes are not transcoded; the caller supplies bytes in that character set
/// (e.g. ECI 26 for UTF-8). Values outside 0..999999 are rejected by the
/// encoder.
pub fn EncodeOptions::eci(self : EncodeOptions, eci : Int32) -> EncodeOptions {
  { ..self, eci: Some(eci), }
}

///|
/// Starts the symbol with FNC1, marking the payload as GS1 application
/// identifier data (ASCII 29 separates variable-length fields).
pub fn EncodeOptions::gs1(self : EncodeOptions) -> EncodeOptions {
  { ..self, fnc1: true, }
}

///|
/// A finished Aztec symbol.
// Opaque encoded symbol; callers read it through the accessors below.
#warnings("-pub_struct_all_private")
pub struct AztecCode {
  priv compact_mode : Bool
  priv layer_count : Int32
  priv word_count : Int32
  priv mat : Matrix
}

///|
/// Whether the symbol uses the compact family (layers 1..4).
pub fn AztecCode::compact(self : AztecCode) -> Bool {
  self.compact_mode
}

///|
/// Number of data layers.
pub fn AztecCode::layers(self : AztecCode) -> Int32 {
  self.layer_count
}

///|
/// Number of data codewords (stuffing included, check words excluded).
pub fn AztecCode::code_words(self : AztecCode) -> Int32 {
  self.word_count
}

///|
/// The module matrix.
pub fn AztecCode::matrix(self : AztecCode) -> Matrix {
  self.mat
}

///|
/// Side length of the symbol in modules.
pub fn AztecCode::size(self : AztecCode) -> Int32 {
  self.mat.size
}

///|
/// Stuffing: rewrites the mode stream into `word_size`-bit codewords and
/// guarantees no data codeword is all zeros or all ones.
///
/// Two boundary patterns are special:
///   - a word whose bits (excluding the last) are all 1 is cut to `word-1`
///     (last bit cleared) and the next word starts one bit earlier;
///   - a word whose bits (excluding the last) are all 0 gets a 1 in the last
///     position and the next word likewise restarts one bit earlier.
/// Decoding reverses this by noticing codewords 1 and `mask - 1`.
fn stuff_bits(bits : BitBuf, word_size : Int32) -> BitBuf {
  let out = BitBuf::new()
  let n = bits.length()
  let mask = (1 << word_size) - 2
  let mut i = 0
  while i < n {
    let mut word = 0
    for j = 0; j < word_size; j = j + 1 {
      if i + j >= n || bits.get(i + j) {
        word = word | (1 << (word_size - 1 - j))
      }
    }
    if (word & mask) == mask {
      out.append_bits(word & mask, word_size)
      i = i - 1
    } else if (word & mask) == 0 {
      out.append_bits(word | 1, word_size)
      i = i - 1
    } else {
      out.append_bits(word, word_size)
    }
    i = i + word_size
  }
  out
}

///|
/// Appends Reed-Solomon check words so the result fills `total_bits` exactly.
///
/// Some symbol sizes are not a multiple of their word size (`total_bits %
/// word_size` leading zero bits); those pad bits sit *before* the codewords.
fn generate_check_words(
  bits : BitBuf,
  total_bits : Int32,
  word_size : Int32,
) -> BitBuf raise AztecError {
  let data_words_count = bits.length() / word_size
  let total_words = total_bits / word_size
  let field = field_new(word_size)
  let data_words = Array::make(data_words_count, 0)
  for i = 0; i < data_words_count; i = i + 1 {
    data_words[i] = bits.read_code(i * word_size, word_size)
  }
  let all = rs_encode(data_words, total_words - data_words_count, field)
  let out = BitBuf::new()
  let start_pad = total_bits % word_size
  if start_pad > 0 {
    out.append_bits(0, start_pad)
  }
  for i = 0; i < total_words; i = i + 1 {
    out.append_bits(all[i], word_size)
  }
  out
}

///|
/// Mode message: layer count and data codeword count, RS-protected in GF(16).
/// Compact: 2 + 6 data bits -> 28 bits (7 words, 5 check).
/// Full:    5 + 11 data bits -> 40 bits (10 words, 6 check).
fn generate_mode_message(
  compact : Bool,
  layers : Int32,
  words : Int32,
) -> BitBuf raise AztecError {
  let bits = BitBuf::new()
  if compact {
    bits.append_bits(layers - 1, 2)
    bits.append_bits(words - 1, 6)
    generate_check_words(bits, 28, 4)
  } else {
    bits.append_bits(layers - 1, 5)
    bits.append_bits(words - 1, 11)
    generate_check_words(bits, 40, 4)
  }
}

///|
fn draw_bulls_eye(matrix : Matrix, center : Int32, size : Int32) -> Unit {
  let mut i = 0
  while i < size {
    for j = center - i; j <= center + i; j = j + 1 {
      matrix.set(j, center - i)
      matrix.set(j, center + i)
      matrix.set(center - i, j)
      matrix.set(center + i, j)
    }
    i = i + 2
  }
  // Three orientation modules on each of two diagonal corners: top-left and
  // bottom-left get an L, top-right gets a small step.
  matrix.set(center - size, center - size)
  matrix.set(center - size + 1, center - size)
  matrix.set(center - size, center - size + 1)
  matrix.set(center + size, center - size)
  matrix.set(center + size, center - size + 1)
  matrix.set(center + size, center + size - 1)
}

///|
fn draw_mode_message(
  matrix : Matrix,
  compact : Bool,
  matrix_size : Int32,
  msg : BitBuf,
) -> Unit {
  let center = matrix_size / 2
  if compact {
    for i = 0; i < 7; i = i + 1 {
      let offset = center - 3 + i
      if msg.get(i) {
        matrix.set(offset, center - 5)
      }
      if msg.get(i + 7) {
        matrix.set(center + 5, offset)
      }
      if msg.get(20 - i) {
        matrix.set(offset, center + 5)
      }
      if msg.get(27 - i) {
        matrix.set(center - 5, offset)
      }
    }
  } else {
    for i = 0; i < 10; i = i + 1 {
      let offset = center - 5 + i + i / 5
      if msg.get(i) {
        matrix.set(offset, center - 7)
      }
      if msg.get(i + 10) {
        matrix.set(center + 7, offset)
      }
      if msg.get(29 - i) {
        matrix.set(offset, center + 7)
      }
      if msg.get(39 - i) {
        matrix.set(center - 7, offset)
      }
    }
  }
}

///|
/// Encodes raw bytes with the default options (33% EC, automatic layers, no
/// ECI, no FNC1). Use `encode_with` for the other knobs.
pub fn encode(data : Bytes) -> AztecCode raise AztecError {
  encode_with(data, EncodeOptions::new())
}

///|
/// Encodes raw bytes under explicit options.
pub fn encode_with(
  data : Bytes,
  opts : EncodeOptions,
) -> AztecCode raise AztecError {
  if data.length() == 0 {
    raise InvalidParameter("data", "empty payload")
  }
  if opts.min_ecc_percent < 0 || opts.min_ecc_percent > 99 {
    raise InvalidParameter(
      "min_ecc_percent",
      "\{opts.min_ecc_percent} (expected 0..99)",
    )
  }
  match opts.eci {
    Some(eci) =>
      if eci < 0 || eci > 999999 {
        raise InvalidParameter("eci", "\{eci} (expected 0..999999)")
      }
    None => ()
  }
  let hl = high_level_encode(data, { fnc1: opts.fnc1, eci: opts.eci, })
  let ecc_bits = hl.length() * opts.min_ecc_percent / 100 + 11
  let total_size_bits = hl.length() + ecc_bits
  let requested = opts.layers
  let mut compact = false
  let mut layers = 0
  let mut total_bits = 0
  let mut word_size = 0
  let mut stuffed = BitBuf::new()
  if requested != 0 {
    compact = requested < 0
    layers = if requested < 0 { -requested } else { requested }
    let max_layers = if compact { 4 } else { 32 }
    if layers < 1 || layers > max_layers {
      raise InvalidParameter(
        "layers",
        "\{requested} (compact needs -1..-4, full needs 1..32)",
      )
    }
    total_bits = total_bits_in_layer(layers, compact)
    word_size = word_size_for_layers(layers)
    stuffed = stuff_bits(hl, word_size)
    let usable = total_bits - total_bits % word_size
    if stuffed.length() + ecc_bits > usable {
      raise DataTooLarge(total_size_bits)
    }
    // ISO/IEC 24778:2024 4.1 e): error correction has a minimum of 3
    // check codewords, even when a small percentage is requested.
    if stuffed.length() / word_size + 3 > total_bits / word_size {
      raise DataTooLarge(total_size_bits)
    }
    if compact && stuffed.length() > word_size * 64 {
      raise DataTooLarge(total_size_bits)
    }
  } else {
    let mut i = 0
    while true {
      if i > 32 {
        raise DataTooLarge(total_size_bits)
      }
      compact = i <= 3
      layers = if compact { i + 1 } else { i }
      total_bits = total_bits_in_layer(layers, compact)
      if total_size_bits > total_bits {
        i = i + 1
        continue
      }
      if word_size != word_size_for_layers(layers) {
        word_size = word_size_for_layers(layers)
        stuffed = stuff_bits(hl, word_size)
      }
      let usable = total_bits - total_bits % word_size
      if compact && stuffed.length() > word_size * 64 {
        i = i + 1
        continue
      }
      if stuffed.length() + ecc_bits <= usable &&
        stuffed.length() / word_size + 3 <= total_bits / word_size {
        break
      }
      i = i + 1
    }
  }
  let message_bits = generate_check_words(stuffed, total_bits, word_size)
  let words = stuffed.length() / word_size
  let mode_message = generate_mode_message(compact, layers, words)
  // Geometry without reference-grid lines, then the grid grows the matrix.
  let base = (if compact { 11 } else { 14 }) + layers * 4
  let map = Array::make(base, 0)
  let matrix_size = if compact {
    for i = 0; i < base; i = i + 1 {
      map[i] = i
    }
    base
  } else {
    let size = base + 1 + 2 * ((base / 2 - 1) / 15)
    let orig_center = base / 2
    let center = size / 2
    for i = 0; i < orig_center; i = i + 1 {
      let new_offset = i + i / 15
      map[orig_center - i - 1] = center - new_offset - 1
      map[orig_center + i] = center + new_offset + 1
    }
    size
  }
  let matrix = Matrix::new(matrix_size)
  // Data bits in a four-sided spiral of 2-module-thick rings, one ring pair
  // per side of each layer, starting just outside the bullseye.
  let mut row_offset = 0
  for i = 0; i < layers; i = i + 1 {
    let row_size = (layers - i) * 4 + (if compact { 9 } else { 12 })
    for j = 0; j < row_size; j = j + 1 {
      let column_offset = j * 2
      for k = 0; k < 2; k = k + 1 {
        if message_bits.get(row_offset + column_offset + k) {
          matrix.set(map[i * 2 + k], map[i * 2 + j])
        }
        if message_bits.get(row_offset + row_size * 2 + column_offset + k) {
          matrix.set(map[i * 2 + j], map[base - 1 - i * 2 - k])
        }
        if message_bits.get(row_offset + row_size * 4 + column_offset + k) {
          matrix.set(map[base - 1 - i * 2 - k], map[base - 1 - i * 2 - j])
        }
        if message_bits.get(row_offset + row_size * 6 + column_offset + k) {
          matrix.set(map[base - 1 - i * 2 - j], map[i * 2 + k])
        }
      }
    }
    row_offset = row_offset + row_size * 8
  }
  draw_mode_message(matrix, compact, matrix_size, mode_message)
  if compact {
    draw_bulls_eye(matrix, matrix_size / 2, 5)
  } else {
    draw_bulls_eye(matrix, matrix_size / 2, 7)
    // Reference grid: every 16th row/column through the centre, drawn as
    // alternating modules, in the gaps between data rings.
    let mut i = 0
    let mut j = 0
    while i < base / 2 {
      let mut k = (matrix_size / 2) & 1
      while k < matrix_size {
        matrix.set(matrix_size / 2 - j, k)
        matrix.set(matrix_size / 2 + j, k)
        matrix.set(k, matrix_size / 2 - j)
        matrix.set(k, matrix_size / 2 + j)
        k = k + 2
      }
      i = i + 15
      j = j + 16
    }
  }
  {
    compact_mode: compact,
    layer_count: layers,
    word_count: words,
    mat: matrix,
  }
}

///|
/// Encodes a MoonBit string as UTF-8. ASCII text produces no ECI; text with
/// any byte >= 0x80 is prefixed with ECI 26 (UTF-8) so readers know how to
/// interpret the bytes. Use `encode_with` if you want a different ECI.
pub fn encode_text(text : String) -> AztecCode raise AztecError {
  let bytes = @utf8.encode(text)
  let mut ascii = true
  for i = 0; i < bytes.length(); i = i + 1 {
    if bytes[i].to_int() >= 128 {
      ascii = false
    }
  }
  if ascii {
    encode(bytes)
  } else {
    encode_with(bytes, EncodeOptions::new().eci(26))
  }
}
