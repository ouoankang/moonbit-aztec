// Aztec matrix decoder (sans-IO): module matrix -> bytes + text.
//
// This is the inverse of encode.mbt plus the high-level tables of
// ZXing's Aztec Decoder. It deliberately does NOT locate symbols in images:
// the caller supplies a square matrix sampled from a symbol. ISO/IEC 24778:2024
// clause 4.2 lists reflectance reversal and mirror images as inherent
// behaviours, and clause 14.4.4 requires the reader to determine orientation
// and mirror reversal; at the matrix level this decoder therefore tries the
// four 90-degree rotations, both mirror images, and both polarities, and keeps
// the first hypothesis whose mode message and data checks pass.
//
// Layers:
//   mode message  read from the ring just outside the bullseye, RS(4-bit) in GF(16)
//   raw bits      zig-zag around the data rings, padded by totalBitsInLayer
//   codewords     RS corrected in GF(2^w), w by layer count
//   unstuffing    codeword 1 / mask-1 expand back to w-1 zero/one bits
//   high level    five text modes + BINARY runs + FLG(n) for FNC1 and ECI

///|
/// A decoded Aztec symbol.
// Opaque decode result; fields stay private and are read via accessors.
#warnings("-pub_struct_all_private")
pub struct DecodeResult {
  priv compact_mode : Bool
  priv layer_count : Int32
  priv word_count : Int32
  priv corrected : Int32
  priv rotation : Int32
  priv mirrored : Bool
  priv inverted : Bool
  priv eci_values : Array[Int32]
  priv raw_bytes : Bytes
  priv decoded_text : String
  priv symbology : String
}

///|
pub fn DecodeResult::compact(self : DecodeResult) -> Bool {
  self.compact_mode
}

///|
pub fn DecodeResult::layers(self : DecodeResult) -> Int32 {
  self.layer_count
}

///|
/// Data codeword count recorded in the mode message.
pub fn DecodeResult::code_words(self : DecodeResult) -> Int32 {
  self.word_count
}

///|
/// Number of symbol errors corrected by the data Reed-Solomon decoder.
pub fn DecodeResult::corrected_errors(self : DecodeResult) -> Int32 {
  self.corrected
}

///|
/// Number of clockwise 90-degree rotations that had to be applied before the
/// symbol became readable (0 means the matrix was already upright).
pub fn DecodeResult::rotations(self : DecodeResult) -> Int32 {
  self.rotation
}

///|
/// Whether the symbol only became readable after reflecting the matrix
/// (ISO/IEC 24778:2024 inherent mirror-image behaviour).
pub fn DecodeResult::mirrored(self : DecodeResult) -> Bool {
  self.mirrored
}

///|
/// Whether the symbol only became readable after inverting every module
/// (ISO/IEC 24778:2024 inherent reflectance-reversal behaviour).
pub fn DecodeResult::inverted(self : DecodeResult) -> Bool {
  self.inverted
}

///|
/// Distinct ECI values seen in the stream, in order of first appearance.
pub fn DecodeResult::eci_values(self : DecodeResult) -> Array[Int32] {
  self.eci_values
}

///|
/// `"default"` when no ECI designator was present, otherwise the values
/// comma-separated (e.g. `"26"`).
pub fn DecodeResult::eci_summary(self : DecodeResult) -> String {
  if self.eci_values.length() == 0 {
    "default"
  } else {
    let buf = StringBuilder()
    for i = 0; i < self.eci_values.length(); i = i + 1 {
      if i > 0 {
        buf.write_char(',')
      }
      buf.write_string(self.eci_values[i].to_string())
    }
    buf.to_string()
  }
}

///|
/// Raw payload bytes as carried by the symbol, before any text interpretation
/// (for ECI 26 text this is the UTF-8 byte sequence; see `text` for decoding).
pub fn DecodeResult::bytes(self : DecodeResult) -> Bytes {
  self.raw_bytes
}

///|
/// Text view of `bytes`: default, ECI 1 and ECI 3 are decoded as ISO-8859-1
/// and ECI 26 as UTF-8 (lossy). No other character set is transcoded: every
/// other ECI (including 27/170) falls back to mapping each byte 1:1 to the
/// same code point, so nothing from `bytes()` is ever lost and ASCII payloads
/// under ECI 27/170 still read as ASCII.
pub fn DecodeResult::text(self : DecodeResult) -> String {
  self.decoded_text
}

///|
/// Symbology identifier from ISO/IEC 24778:2024 clause 16.4: `"]z0"` for an
/// ordinary symbol, `"]z1"` when FNC1 is the first byte (GS1), and `"]z2"`
/// when FNC1 follows a 1-letter or 2-digit AIM application indicator.
/// Structured Append (which would add 6 to the modifier) is not decoded.
pub fn DecodeResult::symbology_identifier(self : DecodeResult) -> String {
  self.symbology
}

///|
/// Matrix size implied by the layer count.
fn symbol_size(layers : Int32, compact : Bool) -> Int32 {
  let base = (if compact { 11 } else { 14 }) + layers * 4
  if compact {
    base
  } else {
    base + 1 + 2 * ((base / 2 - 1) / 15)
  }
}

///|
/// Reads the module at canonical `(x, y)` after optionally reflecting the
/// matrix horizontally (`mirrored`), inverting its polarity (`inverted`), and
/// rotating it `rot` quarter-turns. Reflection is undone first, so `rot` has
/// the same meaning for mirrored and unmirrored input: the number of clockwise
/// quarter-turns that make the (de-mirrored) matrix upright. For non-mirrored,
/// non-inverted input this is exactly the original four-rotation formula.
fn get_rot(
  m : Matrix,
  x : Int32,
  y : Int32,
  rot : Int32,
  mirrored : Bool,
  inverted : Bool,
) -> Bool {
  let n = m.size
  let (cx, cy) = match (mirrored, rot) {
    (false, 0) => (x, y)
    (false, 1) => (y, n - 1 - x)
    (false, 2) => (n - 1 - x, n - 1 - y)
    (false, _) => (n - 1 - y, x)
    (true, 0) => (n - 1 - x, y)
    (true, 1) => (n - 1 - y, n - 1 - x)
    (true, 2) => (x, n - 1 - y)
    (true, _) => (y, x)
  }
  let v = m.get_unsafe(cx, cy)
  if inverted {
    !v
  } else {
    v
  }
}

///|
/// Collects the mode message bits around the bullseye in the order the
/// encoder wrote them: top, right, bottom (right-to-left), left (bottom-up).
fn read_mode_bits(
  m : Matrix,
  rot : Int32,
  compact : Bool,
  mirrored : Bool,
  inverted : Bool,
) -> Array[Bool] {
  let center = m.size / 2
  if compact {
    let bits = Array::make(28, false)
    for i = 0; i < 7; i = i + 1 {
      let offset = center - 3 + i
      bits[i] = get_rot(m, offset, center - 5, rot, mirrored, inverted)
      bits[i + 7] = get_rot(m, center + 5, offset, rot, mirrored, inverted)
      bits[20 - i] = get_rot(m, offset, center + 5, rot, mirrored, inverted)
      bits[27 - i] = get_rot(m, center - 5, offset, rot, mirrored, inverted)
    }
    bits
  } else {
    let bits = Array::make(40, false)
    for i = 0; i < 10; i = i + 1 {
      let offset = center - 5 + i + i / 5
      bits[i] = get_rot(m, offset, center - 7, rot, mirrored, inverted)
      bits[i + 10] = get_rot(m, center + 7, offset, rot, mirrored, inverted)
      bits[29 - i] = get_rot(m, offset, center + 7, rot, mirrored, inverted)
      bits[39 - i] = get_rot(m, center - 7, offset, rot, mirrored, inverted)
    }
    bits
  }
}

///|
/// Packs a boolean bit array into words, most-significant bit first.
fn bits_to_words(
  bits : Array[Bool],
  word_size : Int32,
  start : Int32,
  count : Int32,
) -> Array[Int32] {
  let out = Array::make(count, 0)
  for w = 0; w < count; w = w + 1 {
    let mut v = 0
    for j = 0; j < word_size; j = j + 1 {
      v = v << 1
      if bits[start + w * word_size + j] {
        v = v | 1
      }
    }
    out[w] = v
  }
  out
}

///|
/// Decodes a candidate mode message. Returns `(compact, layers, words)`.
fn decode_mode_message(
  m : Matrix,
  rot : Int32,
  compact : Bool,
  mirrored : Bool,
  inverted : Bool,
) -> (Int32, Int32) raise AztecError {
  // Guard the mode-message ring coordinates before reading: compact needs at
  // least a 15x15 (layer 1) and full a 19x19 (layer 1) matrix, so smaller odd
  // inputs (e.g. 11x11 Runes or 13x13 squares) cannot index out of bounds.
  if (if compact { m.size < 15 } else { m.size < 19 }) {
    raise InvalidSymbolFormat(
      "mode message: size \{m.size} is too small for a \{if compact { "compact" } else { "full" }} symbol",
    )
  }
  let bits = read_mode_bits(m, rot, compact, mirrored, inverted)
  let total_words = if compact { 7 } else { 10 }
  let data_words = if compact { 2 } else { 4 }
  let words = bits_to_words(bits, 4, 0, total_words)
  let field = field_new(4)
  let (corrected_words, _errs) = rs_decode(
    words,
    total_words - data_words,
    field,
  )
  // Reassemble the corrected data bits from the first data words.
  let mut data_bits = 0
  for i = 0; i < data_words; i = i + 1 {
    for j = 0; j < 4; j = j + 1 {
      data_bits = data_bits << 1
      if ((corrected_words[i] >> (3 - j)) & 1) == 1 {
        data_bits = data_bits | 1
      }
    }
  }
  let (layers, count) = if compact {
    ((data_bits >> 6) + 1, (data_bits & 0x3F) + 1)
  } else {
    ((data_bits >> 11) + 1, (data_bits & 0x7FF) + 1)
  }
  let max_layers = if compact { 4 } else { 32 }
  if layers < 1 || layers > max_layers {
    raise InvalidSymbolFormat("mode message: layers \{layers} out of range")
  }
  if symbol_size(layers, compact) != m.size {
    raise InvalidSymbolFormat(
      "mode message: \{layers} layers need size \{symbol_size(layers, compact)}, matrix is \{m.size}",
    )
  }
  let word_size = word_size_for_layers(layers)
  let max_words = total_bits_in_layer(layers, compact) / word_size
  if count < 1 || count >= max_words {
    raise InvalidSymbolFormat(
      "mode message: codeword count \{count} out of range",
    )
  }
  (layers, count)
}

///|
/// Reads the layer bits in the order the encoder placed them.
fn extract_raw_bits(
  m : Matrix,
  rot : Int32,
  compact : Bool,
  layers : Int32,
  mirrored : Bool,
  inverted : Bool,
) -> Array[Bool] {
  let base = (if compact { 11 } else { 14 }) + layers * 4
  let map = Array::make(base, 0)
  if compact {
    for i = 0; i < base; i = i + 1 {
      map[i] = i
    }
  } else {
    let orig_center = base / 2
    let center = m.size / 2
    for i = 0; i < orig_center; i = i + 1 {
      let new_offset = i + i / 15
      map[orig_center - i - 1] = center - new_offset - 1
      map[orig_center + i] = center + new_offset + 1
    }
  }
  let total = total_bits_in_layer(layers, compact)
  let raw = Array::make(total, false)
  let mut row_offset = 0
  for i = 0; i < layers; i = i + 1 {
    let row_size = (layers - i) * 4 + (if compact { 9 } else { 12 })
    let low = i * 2
    let high = base - 1 - low
    for j = 0; j < row_size; j = j + 1 {
      let col_offset = j * 2
      for k = 0; k < 2; k = k + 1 {
        raw[row_offset + col_offset + k] = get_rot(
          m,
          map[low + k],
          map[low + j],
          rot,
          mirrored,
          inverted,
        )
        raw[row_offset + 2 * row_size + col_offset + k] = get_rot(
          m,
          map[low + j],
          map[high - k],
          rot,
          mirrored,
          inverted,
        )
        raw[row_offset + 4 * row_size + col_offset + k] = get_rot(
          m,
          map[high - k],
          map[high - j],
          rot,
          mirrored,
          inverted,
        )
        raw[row_offset + 6 * row_size + col_offset + k] = get_rot(
          m,
          map[high - j],
          map[low + k],
          rot,
          mirrored,
          inverted,
        )
      }
    }
    row_offset = row_offset + row_size * 8
  }
  raw
}

///|
/// RS-corrects the data codewords and removes bit stuffing.
fn correct_and_unstuff(
  raw : Array[Bool],
  layers : Int32,
  data_word_count : Int32,
) -> (BitBuf, Int32) raise AztecError {
  let word_size = word_size_for_layers(layers)
  let field = field_new(word_size)
  let total_words = raw.length() / word_size
  let ec_count = total_words - data_word_count
  if ec_count <= 0 {
    raise InvalidSymbolFormat("data: no error correction words")
  }
  let offset = raw.length() % word_size
  let words = bits_to_words(raw, word_size, offset, total_words)
  let (corrected_words, corrected) = rs_decode(words, ec_count, field)
  let mask = (1 << word_size) - 1
  for i = 0; i < data_word_count; i = i + 1 {
    let w = corrected_words[i]
    if w == 0 || w == mask {
      raise InvalidSymbolFormat("data: illegal all-zero/all-one codeword")
    }
  }
  let out = BitBuf::new()
  for i = 0; i < data_word_count; i = i + 1 {
    let w = corrected_words[i]
    if w == 1 || w == mask - 1 {
      for _k = 0; _k < word_size - 1; _k = _k + 1 {
        out.push(w > 1)
      }
    } else {
      for bit = word_size - 1; bit >= 0; bit = bit - 1 {
        out.push(((w >> bit) & 1) == 1)
      }
    }
  }
  (out, corrected)
}

///|
/// One entry of a text-mode decoding table.
priv enum Entry {
  /// A single byte.
  One(Int32)
  /// Two bytes, used by the PUNCT pairs (CR LF, ". ", ", ", ": ").
  Two(Int32, Int32)
  /// Latch to a mode and stay there.
  Latch(Int32)
  /// Use a mode for one code, then return to the latched mode.
  Shift(Int32)
  /// FLG(n): FNC1 or ECI designator.
  Flg
}

///|
/// Table lookup for the five text modes (mirrors ZXing's decoder tables).
fn table_entry(table : Int32, code : Int32) -> Entry {
  if table == MODE_UPPER {
    if code == 0 {
      Entry::Shift(MODE_PUNCT)
    } else if code == 1 {
      Entry::One(32)
    } else if code <= 27 {
      Entry::One(65 + code - 2)
    } else if code == 28 {
      Entry::Latch(MODE_LOWER)
    } else if code == 29 {
      Entry::Latch(MODE_MIXED)
    } else if code == 30 {
      Entry::Latch(MODE_DIGIT)
    } else {
      Entry::Shift(6)
    }
  } else if table == MODE_LOWER {
    if code == 0 {
      Entry::Shift(MODE_PUNCT)
    } else if code == 1 {
      Entry::One(32)
    } else if code <= 27 {
      Entry::One(97 + code - 2)
    } else if code == 28 {
      Entry::Shift(MODE_UPPER)
    } else if code == 29 {
      Entry::Latch(MODE_MIXED)
    } else if code == 30 {
      Entry::Latch(MODE_DIGIT)
    } else {
      Entry::Shift(6)
    }
  } else if table == MODE_DIGIT {
    if code == 0 {
      Entry::Shift(MODE_PUNCT)
    } else if code == 1 {
      Entry::One(32)
    } else if code <= 11 {
      Entry::One(48 + code - 2)
    } else if code == 12 {
      Entry::One(44)
    } else if code == 13 {
      Entry::One(46)
    } else if code == 14 {
      Entry::Latch(MODE_UPPER)
    } else {
      Entry::Shift(MODE_UPPER)
    }
  } else if table == MODE_MIXED {
    if code == 0 {
      Entry::Shift(MODE_PUNCT)
    } else if code <= 27 {
      // 1 -> space, then C0 controls, US, @ \ ^ _ ` | ~ DEL in order.
      let mixed : Array[Int32] = [
        32, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 27, 28, 29, 30, 31, 64, 92,
        94, 95, 96, 124, 126, 127,
      ]
      Entry::One(mixed[code - 1])
    } else if code == 28 {
      Entry::Latch(MODE_LOWER)
    } else if code == 29 {
      Entry::Latch(MODE_UPPER)
    } else if code == 30 {
      Entry::Latch(MODE_PUNCT)
    } else {
      Entry::Shift(6)
    }
  } else if table == MODE_PUNCT {
    if code == 0 {
      Entry::Flg
    } else if code == 1 {
      Entry::One(13)
    } else if code == 2 {
      Entry::Two(13, 10)
    } else if code == 3 {
      Entry::Two(46, 32)
    } else if code == 4 {
      Entry::Two(44, 32)
    } else if code == 5 {
      Entry::Two(58, 32)
    } else if code == 31 {
      Entry::Latch(MODE_UPPER)
    } else {
      let punct : Array[Int32] = [
        33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 58, 59, 60, 61,
        62, 63, 91, 93, 123, 125,
      ]
      Entry::One(punct[code - 6])
    }
  } else {
    // No other table has entries; treat as upper for totality.
    Entry::One(63)
  }
}

///|
/// Appends the bytes of one decoded segment to the output text buffer using
/// its ECI's character set.
fn append_segment_text(
  out : StringBuilder,
  bytes : Array[Byte],
  eci : Int32,
) -> Unit {
  let b = Bytes::from_array(bytes)
  if eci == 26 {
    out.write_string(@utf8.decode_lossy(b))
  } else {
    // Default (no ECI) and ECI 1/3 are ISO-8859-1; ASCII and unknown ECIs map
    // byte-for-byte to the same code points so raw bytes are never dropped.
    for i = 0; i < b.length(); i = i + 1 {
      out.write_char(b[i].to_int().unsafe_to_char())
    }
  }
}

///|
fn has_fnc1_at(fnc1_at : Array[Int32], pos : Int32) -> Bool {
  let mut found = false
  for i = 0; i < fnc1_at.length(); i = i + 1 {
    if fnc1_at[i] == pos {
      found = true
    }
  }
  found
}

///|
fn is_ascii_alpha(b : Byte) -> Bool {
  let c = b.to_int()
  (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
}

///|
fn is_ascii_digit(b : Byte) -> Bool {
  let c = b.to_int()
  c >= 48 && c <= 57
}

///|
/// Symbol identifier modifier per ISO/IEC 24778:2024 clause 16.4: FNC1 as the
/// first byte marks GS1 (`]z1`), FNC1 after one letter or two digits marks an
/// AIM application indicator (`]z2`); anything else is plain `]z0`.
fn symbology_identifier(bytes : Bytes, fnc1_at : Array[Int32]) -> String {
  if has_fnc1_at(fnc1_at, 0) {
    "]z1"
  } else if bytes.length() > 1 &&
    is_ascii_alpha(bytes[0]) &&
    has_fnc1_at(fnc1_at, 1) {
    "]z2"
  } else if bytes.length() > 2 &&
    is_ascii_digit(bytes[0]) &&
    is_ascii_digit(bytes[1]) &&
    has_fnc1_at(fnc1_at, 2) {
    "]z2"
  } else {
    "]z0"
  }
}

///|
/// High-level decode: bit stream -> (raw bytes, text, ECI values used,
/// symbology identifier).
fn high_level_decode(
  bits : BitBuf,
) -> (Bytes, String, Array[Int32], String) raise AztecError {
  let end = bits.length()
  let mut index = 0
  let mut latch = MODE_UPPER
  let mut shift = MODE_UPPER
  let all : Array[Byte] = []
  let current : Array[Byte] = []
  let mut current_eci = 3 // ISO-8859-1 default
  let eci_values : Array[Int32] = []
  let fnc1_at : Array[Int32] = []
  let text = StringBuilder()
  while index < end {
    if shift == 6 {
      // BINARY run.
      if end - index < 5 {
        break
      }
      let mut length = bits.read_code(index, 5)
      index = index + 5
      if length == 0 {
        if end - index < 11 {
          break
        }
        length = bits.read_code(index, 11) + 31
        index = index + 11
      }
      for _i = 0; _i < length; _i = _i + 1 {
        if end - index < 8 {
          index = end
          break
        }
        let code = bits.read_code(index, 8)
        index = index + 8
        current.push(code.to_byte())
        all.push(code.to_byte())
      }
      shift = latch
      continue
    }
    let size = if shift == MODE_DIGIT { 4 } else { 5 }
    if end - index < size {
      break
    }
    let code = bits.read_code(index, size)
    index = index + size
    match table_entry(shift, code) {
      Entry::One(b) => {
        current.push(b.to_byte())
        all.push(b.to_byte())
        shift = latch
      }
      Entry::Two(b1, b2) => {
        current.push(b1.to_byte())
        current.push(b2.to_byte())
        all.push(b1.to_byte())
        all.push(b2.to_byte())
        shift = latch
      }
      Entry::Latch(target) => {
        latch = target
        shift = target
      }
      Entry::Shift(target) => {
        latch = shift
        shift = target
      }
      Entry::Flg => {
        if end - index < 3 {
          break
        }
        let n = bits.read_code(index, 3)
        index = index + 3
        // FLG changes interpretation of all following bytes: flush first.
        append_segment_text(text, current, current_eci)
        current.clear()
        if n == 0 {
          // FNC1: ASCII 29 (group separator), emitted literally.
          all.push((29).to_byte())
          fnc1_at.push(all.length() - 1)
          text.write_char((29).unsafe_to_char())
        } else if n == 7 {
          raise InvalidSymbolFormat("FLG(7) is reserved")
        } else {
          let mut eci = 0
          let mut bad = false
          if end - index < 4 * n {
            raise InvalidSymbolFormat("truncated ECI designator")
          }
          for _d = 0; _d < n; _d = _d + 1 {
            let digit = bits.read_code(index, 4)
            index = index + 4
            if digit < 2 || digit > 11 {
              bad = true
            } else {
              eci = eci * 10 + (digit - 2)
            }
          }
          if bad {
            raise InvalidSymbolFormat("ECI designator has a non-decimal digit")
          }
          let mut known = false
          for i = 0; i < eci_values.length(); i = i + 1 {
            if eci_values[i] == eci {
              known = true
            }
          }
          if !known {
            eci_values.push(eci)
          }
          current_eci = eci
        }
        shift = latch
      }
    }
  }
  append_segment_text(text, current, current_eci)
  let raw = Bytes::from_array(all)
  (raw, text.to_string(), eci_values, symbology_identifier(raw, fnc1_at))
}

///|
/// Full decode of one orientation hypothesis.
fn decode_oriented(
  m : Matrix,
  rot : Int32,
  compact : Bool,
  layers : Int32,
  words : Int32,
  mirrored : Bool,
  inverted : Bool,
) -> DecodeResult raise AztecError {
  let raw = extract_raw_bits(m, rot, compact, layers, mirrored, inverted)
  let (bits, corrected) = correct_and_unstuff(raw, layers, words)
  let (bytes, text, eci_values, symbology) = high_level_decode(bits)
  {
    compact_mode: compact,
    layer_count: layers,
    word_count: words,
    corrected,
    rotation: rot,
    mirrored,
    inverted,
    eci_values,
    raw_bytes: bytes,
    decoded_text: text,
    symbology,
  }
}

///|
/// Decodes a sampled module matrix. Following ISO/IEC 24778:2024 inherent
/// behaviours (clause 4.2) and the reference decode algorithm (14.4.4), it
/// tries the four 90-degree rotations, both mirror images and both polarities
/// (normal and reflectance-reversed), against both compact/full mode-message
/// rings, and returns the first consistent result. Normal upright input is
/// tried first, so its `rotations()`, `mirrored()` and `inverted()` are all
/// zero/false and earlier behaviour is unchanged.
///
/// Raises `InvalidSymbolFormat` if no orientation carries a plausible mode
/// message, and `UncorrectableError` if one did but the data block could not
/// be recovered.
pub fn decode(matrix : Matrix) -> DecodeResult raise AztecError {
  let n = matrix.size
  if n < 11 || n % 2 == 0 {
    raise InvalidSymbolFormat(
      "matrix size \{n} is not a valid Aztec side length",
    )
  }
  let mut had_candidate = false
  for polarity = 0; polarity < 2; polarity = polarity + 1 {
    let inverted = polarity == 1
    for reflection = 0; reflection < 2; reflection = reflection + 1 {
      let mirrored = reflection == 1
      for rot = 0; rot < 4; rot = rot + 1 {
        for hyp = 0; hyp < 2; hyp = hyp + 1 {
          let compact = hyp == 0
          let mode = decode_mode_message(
            matrix, rot, compact, mirrored, inverted,
          ) catch {
            _ => continue
          }
          let (layers, words) = mode
          had_candidate = true
          let result = decode_oriented(
            matrix, rot, compact, layers, words, mirrored, inverted,
          ) catch {
            _ => continue
          }
          return result
        }
      }
    }
  }
  if had_candidate {
    raise UncorrectableError
  }
  raise InvalidSymbolFormat(
    "no valid Aztec mode message in any rotation, mirror image or polarity",
  )
}
