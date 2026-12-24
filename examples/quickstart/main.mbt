///|
fn main {
  // 1. Encode ordinary text and decode it back through ASCII round-trip.
  let code = try! @aztec.encode_text("HELLO-123")
  println(
    "encode: compact=\{code.compact()} layers=\{code.layers()} size=\{code.size()}",
  )
  let ascii = code.matrix().to_ascii(0)
  let decoded = try! @aztec.decode(try! @aztec.Matrix::from_ascii(ascii))
  println(
    "decode: text=\{decoded.text()} symbology=\{decoded.symbology_identifier()}",
  )

  // 2. Mirror the module matrix horizontally (ISO/IEC 24778:2024 4.2 b inherent).
  let mirrored_rows : Array[String] = []
  for row in ascii.split("\n") {
    let chars = row.to_array()
    let rev : Array[Char] = []
    for i = chars.length() - 1; i >= 0; i = i - 1 {
      rev.push(chars[i])
    }
    mirrored_rows.push(String::from_array(rev))
  }
  let mirrored = try! @aztec.decode(
    try! @aztec.Matrix::from_ascii(mirrored_rows.join("\n")),
  )
  println("mirrored: text=\{mirrored.text()} mirrored=\{mirrored.mirrored()}")

  // 3. GS1 / FNC1 with options: bytes keep FNC1 as 0x1D and report "]z1".
  let gs1 = try! @aztec.encode_with(
    b"0101234567890128",
    @aztec.EncodeOptions::new().gs1().min_ecc_percent(30),
  )
  let gs1_back = try! @aztec.decode(gs1.matrix())
  println(
    "gs1: symbology=\{gs1_back.symbology_identifier()} first_byte=\{gs1_back.bytes()[0].to_int()}",
  )
}
