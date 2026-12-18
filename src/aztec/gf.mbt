// Finite fields GF(2^w) used by Aztec Code.
//
// Aztec is unusual among 2D symbols in that the codeword width -- and with it
// the field the Reed-Solomon code lives in -- depends on the symbol size:
//
//     word size 4   GF(16)    mode message          x^4  + x + 1
//     word size 6   GF(64)    compact data          x^6  + x + 1
//     word size 8   GF(256)   full layers 4..8      x^8  + x^5 + x^3 + x^2 + 1
//     word size 10  GF(1024)  full layers 9..22     x^10 + x^3 + 1
//     word size 12  GF(4096)  full layers 23..32    x^12 + x^6 + x^5 + x^3 + 1
//
// All five use generator base 1: the generator polynomial of a t-error-correcting
// block is (x - a^1)(x - a^2)...(x - a^t). Addition is XOR in every one of them.

///|
pub struct Field {
  word_size : Int32
  size : Int32
  poly : Int32
  exp : Array[Int32]
  log : Array[Int32]
}

///|
/// Primitive polynomial for an Aztec codeword width.
fn primitive_poly(word_size : Int32) -> Int32 raise AztecError {
  match word_size {
    4 => 0x13
    6 => 0x43
    8 => 0x12D
    10 => 0x409
    12 => 0x1069
    _ =>
      raise InvalidParameter(
        "word_size",
        "\{word_size} (expected 4, 6, 8, 10 or 12)",
      )
  }
}

///|
/// Builds exp/log tables for the field. `exp` is doubled so exponents up to
/// `2*(size-1)` can be looked up without a modulo in the hot path.
fn field_new(word_size : Int32) -> Field raise AztecError {
  let poly = primitive_poly(word_size)
  let size = 1 << word_size
  let order = size - 1
  let exp = Array::make(2 * size, 0)
  let log = Array::make(size, 0)
  let mut x = 1
  for i = 0; i < order; i = i + 1 {
    exp[i] = x
    log[x] = i
    x = x << 1
    if (x & size) != 0 {
      x = x ^ poly
    }
  }
  for i = order; i < 2 * size; i = i + 1 {
    exp[i] = exp[i - order]
  }
  { word_size, size, poly, exp, log, }
}

///|
fn Field::mul(self : Field, a : Int32, b : Int32) -> Int32 {
  if a == 0 || b == 0 {
    0
  } else {
    self.exp[self.log[a] + self.log[b]]
  }
}

///|
fn Field::inv(self : Field, a : Int32) -> Int32 raise AztecError {
  if a == 0 {
    raise InvalidParameter("field_inverse", "0")
  }
  let order = self.size - 1
  self.exp[(order - self.log[a]) % order]
}

///|
/// `a`'s log index, used directly by the Reed-Solomon locator searches.
fn Field::exp_of(self : Field, power : Int32) -> Int32 {
  let order = self.size - 1
  let mut p = power % order
  if p < 0 {
    p = p + order
  }
  self.exp[p]
}
