// High-level encoding: bytes -> a compact bit stream in the five text modes.
//
// This is a dynamic program over prefixes, implemented in MoonBit following
// the algorithm rules of ZXing's Aztec HighLevelEncoder (Apache-2.0, see NOTICE).
// For each prefix it keeps the set of
// non-dominated states (mode, pending binary-shift run, tokens, bit count)
// and prunes any state provably worse than another. The output is *not* byte
// aligned and is not yet split into codewords; stuffing and Reed-Solomon
// happen in encode.mbt.
//
// Modes and their widths:
//
//   UPPER 5 bits  A-Z, space, latches
//   LOWER 5 bits  a-z, space, latches
//   DIGIT 4 bits  0-9, space, comma, period
//   MIXED 5 bits  control characters, @ \ ^ _ ` | ~ DEL, latches
//   PUNCT 5 bits  punctuation, FLG(n) escape, latches
//   BINARY        raw bytes, entered with CTRL_BS and a length prefix

///|
const MODE_UPPER : Int32 = 0

///|
const MODE_LOWER : Int32 = 1

///|
const MODE_DIGIT : Int32 = 2

///|
const MODE_MIXED : Int32 = 3

///|
const MODE_PUNCT : Int32 = 4

///|
/// Persistent token list, newest first. Tokens reference positions in the
/// source bytes; nothing is copied until the winning state is serialised.
priv enum Token {
  Empty
  Simple(Token, Int32, Int32)
  BinaryRun(Token, Int32, Int32)
}

///|
fn token_prev(tok : Token) -> Token {
  match tok {
    Empty => Empty
    Simple(prev, _, _) => prev
    BinaryRun(prev, _, _) => prev
  }
}

///|
fn token_add(tok : Token, value : Int32, bits : Int32) -> Token {
  Simple(tok, value, bits)
}

///|
fn token_add_binary_run(tok : Token, start : Int32, count : Int32) -> Token {
  BinaryRun(tok, start, count)
}

///|
/// Cost of keeping a binary shift run of `count` bytes open, used for the
/// dominance comparison between states. These are the header sizes the format
/// charges: 10 bits up to 31 bytes, 20 up to 62, 21 beyond (31 + 16-bit length).
fn binary_shift_cost(count : Int32) -> Int32 {
  if count > 62 {
    21
  } else if count > 31 {
    20
  } else if count > 0 {
    10
  } else {
    0
  }
}

///|
/// One candidate encoding of the prefix read so far.
///
/// `mode` is the mode the encoder will be in after the pending binary run
/// (if any) is closed. `token` does not yet contain a token for bytes still
/// pending in binary shift mode; `binary_bytes` counts them.
priv struct State {
  token : Token
  mode : Int32
  binary_bytes : Int32
  bit_count : Int32
  binary_cost : Int32
}

///|
fn state_make(
  token : Token,
  mode : Int32,
  binary_bytes : Int32,
  bit_count : Int32,
) -> State {
  {
    token,
    mode,
    binary_bytes,
    bit_count,
    binary_cost: binary_shift_cost(binary_bytes),
  }
}

///|
priv struct HlEnv {
  char_map : Array[Array[Int32]]
  latch : Array[Array[Int32]]
  shift : Array[Array[Int32]]
}

///|
/// Latch cost table: high half-word = bit count, low 16 bits = bit values.
fn build_latch() -> Array[Array[Int32]] {
  [
    [
      0,
      (5 << 16) + 28,
      (5 << 16) + 30,
      (5 << 16) + 29,
      (10 << 16) + (29 << 5) + 30,
    ],
    [
      (9 << 16) + (30 << 4) + 14,
      0,
      (5 << 16) + 30,
      (5 << 16) + 29,
      (10 << 16) + (29 << 5) + 30,
    ],
    [
      (4 << 16) + 14,
      (9 << 16) + (14 << 5) + 28,
      0,
      (9 << 16) + (14 << 5) + 29,
      (14 << 16) + (14 << 10) + (29 << 5) + 30,
    ],
    [
      (5 << 16) + 29,
      (5 << 16) + 28,
      (10 << 16) + (29 << 5) + 30,
      0,
      (5 << 16) + 30,
    ],
    [
      (5 << 16) + 31,
      (10 << 16) + (31 << 5) + 28,
      (10 << 16) + (31 << 5) + 30,
      (10 << 16) + (31 << 5) + 29,
      0,
    ],
  ]
}

///|
/// Shift codes for single-character mode changes; -1 means "no shift".
/// Only shifts into UPPER and PUNCT exist.
fn build_shift() -> Array[Array[Int32]] {
  let t : Array[Array[Int32]] = []
  for i = 0; i < 6; i = i + 1 {
    t.push(Array::make(6, -1))
  }
  t[MODE_UPPER][MODE_PUNCT] = 0
  t[MODE_LOWER][MODE_PUNCT] = 0
  t[MODE_LOWER][MODE_UPPER] = 28
  t[MODE_MIXED][MODE_PUNCT] = 0
  t[MODE_DIGIT][MODE_PUNCT] = 0
  t[MODE_DIGIT][MODE_UPPER] = 15
  t
}

///|
/// Character to code tables for the five text modes; 0 means absent.
///
/// The PUNCT table reproduces ZXing's table byte for byte. Note that code 7
/// is unreachable there (the single-quote entry at index 7 is overwritten by
/// the one at index 12), which is why a double quote is sent as binary by
/// ZXing-compatible encoders; the decoder table still assigns `"` to code 7.
fn build_char_map() -> Array[Array[Int32]] {
  let m : Array[Array[Int32]] = []
  for i = 0; i < 5; i = i + 1 {
    m.push(Array::make(256, 0))
  }
  m[MODE_UPPER][32] = 1
  for c = 65; c <= 90; c = c + 1 {
    m[MODE_UPPER][c] = c - 65 + 2
  }
  m[MODE_LOWER][32] = 1
  for c = 97; c <= 122; c = c + 1 {
    m[MODE_LOWER][c] = c - 97 + 2
  }
  m[MODE_DIGIT][32] = 1
  for c = 48; c <= 57; c = c + 1 {
    m[MODE_DIGIT][c] = c - 48 + 2
  }
  m[MODE_DIGIT][44] = 12
  m[MODE_DIGIT][46] = 13
  let mixed : Array[Int32] = [
    0x00, 0x20, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B,
    0x0C, 0x0D, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F, 0x40, 0x5C, 0x5E, 0x5F, 0x60, 0x7C,
    0x7E, 0x7F,
  ]
  for i = 0; i < mixed.length(); i = i + 1 {
    m[MODE_MIXED][mixed[i]] = i
  }
  let punct : Array[Int32] = [
    0x00, 0x0D, 0x00, 0x00, 0x00, 0x00, 0x21, 0x27, 0x23, 0x24, 0x25, 0x26, 0x27,
    0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E,
    0x3F, 0x5B, 0x5D, 0x7B, 0x7D,
  ]
  for i = 0; i < punct.length(); i = i + 1 {
    if punct[i] > 0 {
      m[MODE_PUNCT][punct[i]] = i
    }
  }
  m
}

///|
fn build_env() -> HlEnv {
  { char_map: build_char_map(), latch: build_latch(), shift: build_shift(), }
}

///|
fn state_latch_and_append(
  env : HlEnv,
  s : State,
  mode : Int32,
  value : Int32,
) -> State {
  let mut token = s.token
  let mut bit_count = s.bit_count
  if mode != s.mode {
    let latch = env.latch[s.mode][mode]
    token = token_add(token, latch & 0xFFFF, latch >> 16)
    bit_count = bit_count + (latch >> 16)
  }
  let width = if mode == MODE_DIGIT { 4 } else { 5 }
  token = token_add(token, value, width)
  state_make(token, mode, 0, bit_count + width)
}

///|
fn state_shift_and_append(
  env : HlEnv,
  s : State,
  mode : Int32,
  value : Int32,
) -> State {
  let width = if s.mode == MODE_DIGIT { 4 } else { 5 }
  let mut token = token_add(s.token, env.shift[s.mode][mode], width)
  token = token_add(token, value, 5)
  state_make(token, s.mode, 0, s.bit_count + width + 5)
}

///|
fn state_add_binary_shift_char(env : HlEnv, s : State, index : Int32) -> State {
  let mut token = s.token
  let mut mode = s.mode
  let mut bit_count = s.bit_count
  if s.mode == MODE_PUNCT || s.mode == MODE_DIGIT {
    let latch = env.latch[mode][MODE_UPPER]
    token = token_add(token, latch & 0xFFFF, latch >> 16)
    bit_count = bit_count + (latch >> 16)
    mode = MODE_UPPER
  }
  let delta = if s.binary_bytes == 0 || s.binary_bytes == 31 {
    18
  } else if s.binary_bytes == 62 {
    9
  } else {
    8
  }
  let result = state_make(token, mode, s.binary_bytes + 1, bit_count + delta)
  if result.binary_bytes == 2047 + 31 {
    state_end_binary_shift(result, index + 1)
  } else {
    result
  }
}

///|
fn state_end_binary_shift(s : State, index : Int32) -> State {
  if s.binary_bytes == 0 {
    s
  } else {
    let token = token_add_binary_run(
      s.token,
      index - s.binary_bytes,
      s.binary_bytes,
    )
    state_make(token, s.mode, 0, s.bit_count)
  }
}

///|
/// Dominance: would `a` be at least as good as `b` in every continuation?
fn state_better_or_equal(env : HlEnv, a : State, b : State) -> Bool {
  let mut bits = a.bit_count + (env.latch[a.mode][b.mode] >> 16)
  if a.binary_bytes < b.binary_bytes {
    bits = bits + b.binary_cost - a.binary_cost
  } else if a.binary_bytes > b.binary_bytes && b.binary_bytes > 0 {
    bits = bits + 10
  }
  bits <= b.bit_count
}

///|
/// Appends FLG(n): FNC1 when `eci < 0`, otherwise the decimal ECI designator
/// in DIGIT codes (each digit is value 2..11 in 4 bits).
fn state_append_flg(
  env : HlEnv,
  s : State,
  eci : Int32,
) -> State raise AztecError {
  // PUNCT code 0 is FLG(n); shift to PUNCT and emit it.
  let after_code = state_shift_and_append(env, s, MODE_PUNCT, 0)
  let mut token = after_code.token
  let mut bits_added = 3
  if eci < 0 {
    // FNC1: three zero bits.
    token = token_add(token, 0, 3)
  } else {
    if eci > 999999 {
      raise InvalidParameter("eci", "\{eci} (expected 0..999999)")
    }
    // Decimal digits, most significant first.
    let digits : Array[Int32] = []
    let mut v = eci
    if v == 0 {
      digits.push(0)
    } else {
      while v > 0 {
        digits.push(v % 10)
        v = v / 10
      }
    }
    token = token_add(token, digits.length(), 3)
    let mut i = digits.length() - 1
    while i >= 0 {
      token = token_add(token, digits[i] + 2, 4)
      i = i - 1
    }
    bits_added = bits_added + digits.length() * 4
  }
  state_make(token, s.mode, 0, s.bit_count + bits_added)
}

///|
fn simplify_states(env : HlEnv, states : Array[State]) -> Array[State] {
  let result : Array[State] = []
  for si = 0; si < states.length(); si = si + 1 {
    let new_state = states[si]
    let mut add = true
    let kept : Array[State] = []
    for oi = 0; oi < result.length(); oi = oi + 1 {
      let old_state = result[oi]
      if state_better_or_equal(env, old_state, new_state) {
        add = false
        // Keep the rest of the list untouched.
        for k = oi; k < result.length(); k = k + 1 {
          kept.push(result[k])
        }
        break
      }
      if !state_better_or_equal(env, new_state, old_state) {
        kept.push(old_state)
      }
    }
    if add {
      kept.push(new_state)
    }
    result.clear()
    for k = 0; k < kept.length(); k = k + 1 {
      result.push(kept[k])
    }
  }
  result
}

///|
fn update_state_for_char(
  env : HlEnv,
  states : Array[State],
  index : Int32,
  data : Bytes,
) -> Array[State] {
  let result : Array[State] = []
  let ch = data[index].to_int()
  for si = 0; si < states.length(); si = si + 1 {
    let state = states[si]
    let char_in_current = env.char_map[state.mode][ch] > 0
    let state_no_binary = state_end_binary_shift(state, index)
    for mode = 0; mode <= MODE_PUNCT; mode = mode + 1 {
      let char_in_mode = env.char_map[mode][ch]
      if char_in_mode > 0 {
        if !char_in_current || mode == state.mode || mode == MODE_DIGIT {
          result.push(
            state_latch_and_append(env, state_no_binary, mode, char_in_mode),
          )
        }
        if !char_in_current && env.shift[state.mode][mode] >= 0 {
          result.push(
            state_shift_and_append(env, state_no_binary, mode, char_in_mode),
          )
        }
      }
    }
    if state.binary_bytes > 0 || env.char_map[state.mode][ch] == 0 {
      result.push(state_add_binary_shift_char(env, state, index))
    }
  }
  if result.length() > 1 {
    simplify_states(env, result)
  } else {
    result
  }
}

///|
fn update_state_for_pair(
  env : HlEnv,
  states : Array[State],
  index : Int32,
  pair_code : Int32,
) -> Array[State] {
  let result : Array[State] = []
  for si = 0; si < states.length(); si = si + 1 {
    let state = states[si]
    let state_no_binary = state_end_binary_shift(state, index)
    result.push(
      state_latch_and_append(env, state_no_binary, MODE_PUNCT, pair_code),
    )
    if state.mode != MODE_PUNCT {
      result.push(
        state_shift_and_append(env, state_no_binary, MODE_PUNCT, pair_code),
      )
    }
    if pair_code == 3 || pair_code == 4 {
      let digit_state = state_latch_and_append(
        env,
        state_no_binary,
        MODE_DIGIT,
        16 - pair_code,
      )
      result.push(state_latch_and_append(env, digit_state, MODE_DIGIT, 1))
    }
    if state.binary_bytes > 0 {
      let two = state_add_binary_shift_char(env, state, index)
      result.push(state_add_binary_shift_char(env, two, index + 1))
    }
  }
  simplify_states(env, result)
}

///|
fn append_token(bits : BitBuf, tok : Token, data : Bytes) -> Unit {
  match tok {
    Empty => ()
    Simple(_, value, width) => bits.append_bits(value, width)
    BinaryRun(_, start, count) =>
      for i = 0; i < count; i = i + 1 {
        // A run needs a header before its first byte, and another before byte
        // 31 when the run fits in a 5-bit length (32..62 bytes). Longer runs
        // carry a 16-bit (count - 31) length in the first header instead.
        if i == 0 || (i == 31 && count <= 62) {
          bits.append_bits(31, 5)
          if count > 62 {
            bits.append_bits(count - 31, 16)
          } else if i == 0 {
            bits.append_bits(if count < 31 { count } else { 31 }, 5)
          } else {
            bits.append_bits(count - 31, 5)
          }
        }
        bits.append_bits(data[start + i].to_int(), 8)
      }
  }
}

///|
fn state_to_bits(s : State, data : Bytes) -> BitBuf {
  let ended = state_end_binary_shift(s, data.length())
  let tokens : Array[Token] = []
  let mut tok = ended.token
  while true {
    match tok {
      Empty => break
      _ => {
        tokens.push(tok)
        tok = token_prev(tok)
      }
    }
  }
  let bits = BitBuf::new()
  let mut i = tokens.length() - 1
  while i >= 0 {
    append_token(bits, tokens[i], data)
    i = i - 1
  }
  bits
}

///|
/// High-level options: FNC1 (GS1 mode) and an optional ECI designator emitted
/// at the very start of the stream.
priv struct HlOptions {
  fnc1 : Bool
  eci : Int32?
}

///|
/// Encodes `data` into the packed bit stream that precedes bit stuffing.
fn high_level_encode(data : Bytes, opts : HlOptions) -> BitBuf raise AztecError {
  let env = build_env()
  let mut initial = state_make(Empty, MODE_UPPER, 0, 0)
  if opts.fnc1 {
    initial = state_append_flg(env, initial, -1)
  }
  match opts.eci {
    Some(eci) => initial = state_append_flg(env, initial, eci)
    None => ()
  }
  let mut states : Array[State] = [initial]
  let n = data.length()
  let mut index = 0
  while index < n {
    let ch = data[index].to_int()
    let next = if index + 1 < n { data[index + 1].to_int() } else { 0 }
    let pair_code = if ch == 13 && next == 10 {
      2
    } else if ch == 46 && next == 32 {
      3
    } else if ch == 44 && next == 32 {
      4
    } else if ch == 58 && next == 32 {
      5
    } else {
      0
    }
    if pair_code > 0 {
      states = update_state_for_pair(env, states, index, pair_code)
      index = index + 2
    } else {
      states = update_state_for_char(env, states, index, data)
      index = index + 1
    }
  }
  let mut best = states[0]
  for i = 1; i < states.length(); i = i + 1 {
    if states[i].bit_count < best.bit_count {
      best = states[i]
    }
  }
  state_to_bits(best, data)
}
