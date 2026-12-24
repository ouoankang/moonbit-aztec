// moonbit-aztec — command line front end.
//
// Argument-in / stdout-out: driven from a shell, from CI smoke tests, and
// from scripts/verify_zxing.py for the differential runs.

///|
// Non-zero exit for CLI errors; a no-op if the host has no `process`.
extern "js" fn try_exit(code : Int32) -> Bool =
  #| function(code) {
  #|   if (typeof process !== "undefined" && typeof process.exit === "function") {
  #|     process.exit(code);
  #|     return true;
  #|   }
  #|   return false;
  #| }

///|
/// Prints an error line and, when running under Node, exits with status 1.
fn fail(message : String) -> Unit {
  println(message)
  let _ = try_exit(1)
}

///|
fn usage() -> Unit {
  let text =
    #|moonbit-aztec — Aztec Code (ISO/IEC 24778:2024) encoder / decoder in pure MoonBit
    #|
    #|usage:
    #|  moonbit-aztec encode <payload> [options]
    #|  moonbit-aztec decode --ascii "<rows joined by ;>" [--format kv|text]
    #|  moonbit-aztec info   <payload> [options]
    #|
    #|payload:
    #|  text:<string>     literal text (UTF-8; non-ASCII gets ECI 26 unless --eci says otherwise)
    #|  hex:<hex>         raw bytes, two hex digits each
    #|  <bare string>     treated as text
    #|
    #|encode options:
    #|  --ecc N           minimum error correction percentage, 0..99     (default 33)
    #|  --layers N        -1..-4 compact, 1..32 full, 0 automatic        (default 0)
    #|  --eci N           emit ECI designator N before the payload
    #|  --gs1             start with FNC1 (GS1 mode)
    #|  --border N        quiet zone in modules for text/svg output      (default 0)
    #|  --scale N         pixels per module for svg output               (default 4)
    #|  --format F        text | svg | json                              (default text)
    #|
    #|decode options:
    #|  --format F        kv | text                                      (default kv)
    #|
    #|examples:
    #|  moonbit-aztec encode text:"HELLO-123" --format text --border 2
    #|  moonbit-aztec encode hex:00ff10 --format json
  println(text)
}

///|
fn parse_int(s : String) -> Int32? {
  try @string.parse_int(s) catch {
    _ => None
  } noraise {
    v => Some(v)
  }
}

///|
fn hex_digit(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'a' && c <= 'f' {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else if c >= 'A' && c <= 'F' {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn hex_to_bytes(spec : StringView) -> Bytes? {
  let chars = spec.to_array()
  let n = chars.length()
  if n % 2 != 0 {
    return None
  }
  let out : Array[Byte] = []
  let mut i = 0
  while i < n {
    match (hex_digit(chars[i]), hex_digit(chars[i + 1])) {
      (Some(h), Some(l)) => out.push((h * 16 + l).to_byte())
      _ => return None
    }
    i = i + 2
  }
  Some(Bytes::from_array(out))
}

///|
fn bytes_to_hex(bytes : Bytes) -> String {
  let buf = StringBuilder()
  for i = 0; i < bytes.length(); i = i + 1 {
    let v = bytes[i].to_int()
    let hi = v / 16
    let lo = v % 16
    buf.write_char(
      (if hi < 10 { '0'.to_int() + hi } else { 'a'.to_int() + hi - 10 }).unsafe_to_char(),
    )
    buf.write_char(
      (if lo < 10 { '0'.to_int() + lo } else { 'a'.to_int() + lo - 10 }).unsafe_to_char(),
    )
  }
  buf.to_string()
}

///|
fn ascii_to_matrix(spec : String) -> @aztec.Matrix? {
  let buf = StringBuilder()
  for part in spec.split(";") {
    if part.length() > 0 {
      buf.write_stringview(part)
      buf.write_char('\n')
    }
  }
  try @aztec.Matrix::from_ascii(buf.to_string()) catch {
    _ => None
  } noraise {
    m => Some(m)
  }
}

///|
fn command_index(argv : Array[String]) -> Int32 {
  for i = 0; i < argv.length(); i = i + 1 {
    let a = argv[i]
    if a == "encode" || a == "decode" || a == "info" || a == "help" {
      return i
    }
  }
  -1
}

///|
priv struct Payload {
  bytes : Bytes
  is_text : Bool
}

///|
fn parse_payload(spec : String) -> Payload? {
  if spec.has_prefix("hex:") {
    match hex_to_bytes(spec[4:]) {
      Some(b) => Some({ bytes: b, is_text: false, })
      None => None
    }
  } else if spec.has_prefix("text:") {
    Some({ bytes: @utf8.encode(spec[5:]), is_text: true, })
  } else {
    Some({ bytes: @utf8.encode(spec), is_text: true, })
  }
}

///|
fn has_non_ascii(bytes : Bytes) -> Bool {
  let mut r = false
  for i = 0; i < bytes.length(); i = i + 1 {
    if bytes[i].to_int() >= 128 {
      r = true
    }
  }
  r
}

///|
priv struct CliOptions {
  mut ecc : Int32
  mut layers : Int32
  mut eci : Int32?
  mut gs1 : Bool
  mut border : Int32
  mut scale : Int32
  mut format : String
  mut format_set : Bool
}

///|
fn default_cli_options() -> CliOptions {
  {
    ecc: 33,
    layers: 0,
    eci: None,
    gs1: false,
    border: 0,
    scale: 4,
    format: "text",
    format_set: false,
  }
}

///|
fn run_encode(
  payload_spec : String,
  opts : CliOptions,
  info_only : Bool,
) -> Unit {
  if info_only {
    if opts.format != "text" && opts.format != "json" {
      fail(
        "error: unknown --format \{opts.format} for info (expected text or json)",
      )
      return
    }
  } else if opts.format != "text" &&
    opts.format != "svg" &&
    opts.format != "json" {
    fail("error: unknown --format \{opts.format} (expected text, svg or json)")
    return
  }
  if opts.border < 0 {
    fail("error: --border expects a non-negative integer")
    return
  }
  if opts.format == "svg" && opts.scale <= 0 {
    fail("error: --scale expects a positive integer")
    return
  }
  let payload = match parse_payload(payload_spec) {
    Some(p) => p
    None => {
      fail("error: bad payload specification")
      return
    }
  }
  let mut enc_opts = @aztec.EncodeOptions::new()
    .min_ecc_percent(opts.ecc)
    .layers(opts.layers)
  match opts.eci {
    Some(v) => enc_opts = enc_opts.eci(v)
    None =>
      if payload.is_text && has_non_ascii(payload.bytes) {
        enc_opts = enc_opts.eci(26)
      }
  }
  if opts.gs1 {
    enc_opts = enc_opts.gs1()
  }
  let code = try @aztec.encode_with(payload.bytes, enc_opts) catch {
    e => {
      fail("error: \{@aztec.error_message(e)}")
      return
    }
  } noraise {
    c => c
  }
  if info_only {
    if opts.format == "json" {
      println(
        "{\"compact\":\{code.compact()},\"layers\":\{code.layers()},\"words\":\{code.code_words()},\"size\":\{code.size()},\"ecc\":\{opts.ecc}}",
      )
    } else {
      println(
        "compact=\{code.compact()} layers=\{code.layers()} words=\{code.code_words()} size=\{code.size()} ecc=\{opts.ecc}",
      )
    }
    return
  }
  if opts.format == "json" {
    println(
      "{\"compact\":\{code.compact()},\"layers\":\{code.layers()},\"words\":\{code.code_words()},\"size\":\{code.size()},\"ecc\":\{opts.ecc}}",
    )
  } else if opts.format == "svg" {
    println(code.matrix().to_svg(opts.scale, opts.border))
  } else {
    println(code.matrix().to_ascii(opts.border))
  }
}

///|
fn run_decode(ascii_spec : String, format : String) -> Unit {
  if format != "kv" && format != "text" {
    fail("error: unknown --format \{format} (expected kv or text)")
    return
  }
  let matrix = match ascii_to_matrix(ascii_spec) {
    Some(m) => m
    None => {
      fail("ok=0 error=invalid matrix text")
      return
    }
  }
  let decoded = try @aztec.decode(matrix) catch {
    e => {
      fail("ok=0 error=\{@aztec.error_message(e)}")
      return
    }
  } noraise {
    r => r
  }
  if format == "text" {
    println(decoded.text())
  } else {
    println(
      "ok=1 compact=\{decoded.compact()} layers=\{decoded.layers()} words=\{decoded.code_words()} corrected=\{decoded.corrected_errors()} rotated=\{decoded.rotations()} mirrored=\{decoded.mirrored()} inverted=\{decoded.inverted()} symbology=\{decoded.symbology_identifier()} eci=\{decoded.eci_summary()} bytes_hex=\{bytes_to_hex(decoded.bytes())}",
    )
    println("text=\{decoded.text()}")
  }
}

///|
fn main {
  let argv = @env.args()
  let base = command_index(argv)
  if base < 0 {
    usage()
    fail(
      "error: missing or unknown subcommand (expected encode, decode, info or help)",
    )
    return
  }
  let cmd = argv[base]
  if cmd == "help" {
    usage()
    return
  }
  let opts = default_cli_options()
  let mut payload = ""
  let mut ascii_spec = ""
  let mut i = base + 1
  while i < argv.length() {
    let a = argv[i]
    if a == "--ecc" && i + 1 < argv.length() {
      match parse_int(argv[i + 1]) {
        Some(v) => opts.ecc = v
        None => {
          fail("error: --ecc expects an integer")
          return
        }
      }
      i = i + 2
    } else if a == "--layers" && i + 1 < argv.length() {
      match parse_int(argv[i + 1]) {
        Some(v) => opts.layers = v
        None => {
          fail("error: --layers expects an integer")
          return
        }
      }
      i = i + 2
    } else if a == "--eci" && i + 1 < argv.length() {
      match parse_int(argv[i + 1]) {
        Some(v) => opts.eci = Some(v)
        None => {
          fail("error: --eci expects an integer")
          return
        }
      }
      i = i + 2
    } else if a == "--border" && i + 1 < argv.length() {
      match parse_int(argv[i + 1]) {
        Some(v) => opts.border = v
        None => {
          fail("error: --border expects an integer")
          return
        }
      }
      i = i + 2
    } else if a == "--scale" && i + 1 < argv.length() {
      match parse_int(argv[i + 1]) {
        Some(v) => opts.scale = v
        None => {
          fail("error: --scale expects an integer")
          return
        }
      }
      i = i + 2
    } else if a == "--format" && i + 1 < argv.length() {
      opts.format = argv[i + 1]
      opts.format_set = true
      i = i + 2
    } else if a == "--gs1" {
      opts.gs1 = true
      i = i + 1
    } else if a == "--ascii" && i + 1 < argv.length() {
      ascii_spec = argv[i + 1]
      i = i + 2
    } else if payload == "" && !a.has_prefix("--") {
      payload = a
      i = i + 1
    } else {
      fail("error: unexpected argument \{a}")
      return
    }
  }
  if cmd == "decode" {
    // `decode` reports key=value by default; `encode`/`info` default to text.
    if !opts.format_set {
      opts.format = "kv"
    }
    if ascii_spec == "" {
      fail("error: decode needs --ascii")
      return
    }
    run_decode(ascii_spec, opts.format)
  } else if cmd == "encode" {
    if payload == "" {
      fail("error: encode needs a payload")
      return
    }
    run_encode(payload, opts, false)
  } else {
    if payload == "" {
      fail("error: info needs a payload")
      return
    }
    run_encode(payload, opts, true)
  }
}
