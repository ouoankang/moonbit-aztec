// Growable bit sequence, most-significant bit first.
//
// The encoder and decoder both speak in bit streams: the high-level encoder
// emits variable-width words, stuffing rewrites them into fixed-width
// codewords, and the matrix layout reads them back bit by bit. A dedicated
// type keeps the "is bit i set" questions from turning into shift arithmetic
// scattered across files.

///|
priv struct BitBuf {
  bits : Array[Bool]
}

///|
fn BitBuf::new() -> BitBuf {
  { bits: [], }
}

///|
fn BitBuf::length(self : BitBuf) -> Int32 {
  self.bits.length()
}

///|
fn BitBuf::push(self : BitBuf, bit : Bool) -> Unit {
  self.bits.push(bit)
}

///|
fn BitBuf::get(self : BitBuf, index : Int32) -> Bool {
  self.bits[index]
}

///|
/// Appends the low `count` bits of `value`, most-significant bit first.
/// Bits above `count` are ignored, matching ZXing's `appendBits`.
fn BitBuf::append_bits(self : BitBuf, value : Int32, count : Int32) -> Unit {
  for i = count - 1; i >= 0; i = i - 1 {
    self.bits.push(((value >> i) & 1) == 1)
  }
}

///|
/// Reads `length` bits starting at `start`, most-significant bit first.
fn BitBuf::read_code(self : BitBuf, start : Int32, length : Int32) -> Int32 {
  let mut res = 0
  for i = start; i < start + length; i = i + 1 {
    res = res << 1
    if self.bits[i] {
      res = res | 1
    }
  }
  res
}
