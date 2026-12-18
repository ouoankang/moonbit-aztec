// Square module matrix: the Aztec symbol once all bits have been placed.
//
// Coordinates are `(x, y)` with `x` the column and `y` the row; `y = 0` is the
// top row. That matches ZXing's `BitMatrix.get(x, y)` and keeps the layout
// code in encode.mbt a direct transcription.

///|
/// A square grid of dark/light modules. `bits` is row-major and true means dark.
pub struct Matrix {
  priv size : Int32
  priv bits : Array[Bool]
}

///|
fn Matrix::new(size : Int32) -> Matrix {
  { size, bits: Array::make(size * size, false), }
}

///|
/// Side length in modules.
pub fn Matrix::size(self : Matrix) -> Int32 {
  self.size
}

///|
/// Whether the module at column `x`, row `y` is dark.
pub fn Matrix::get(
  self : Matrix,
  x : Int32,
  y : Int32,
) -> Bool raise AztecError {
  if x < 0 || y < 0 || x >= self.size || y >= self.size {
    raise InvalidParameter(
      "matrix.coord",
      "(\{x}, \{y}) outside \{self.size}x\{self.size}",
    )
  }
  self.bits[y * self.size + x]
}

///|
fn Matrix::get_unsafe(self : Matrix, x : Int32, y : Int32) -> Bool {
  self.bits[y * self.size + x]
}

///|
fn Matrix::set(self : Matrix, x : Int32, y : Int32) -> Unit {
  self.bits[y * self.size + x] = true
}

///|
/// Structural equality of two matrices (size and every module).
pub fn Matrix::equals(self : Matrix, other : Matrix) -> Bool {
  if self.size != other.size {
    return false
  }
  for i = 0; i < self.bits.length(); i = i + 1 {
    if self.bits[i] != other.bits[i] {
      return false
    }
  }
  true
}

///|
/// Alias for `equals`, convenient in assertions.
pub fn Matrix::same(self : Matrix, other : Matrix) -> Bool {
  self.equals(other)
}

///|
/// Renders the matrix as `#` (dark) and `.` (light) rows, optionally surrounded
/// by a quiet zone of `border` modules (a negative border is treated as 0).
/// The result has no trailing newline.
pub fn Matrix::to_ascii(self : Matrix, border : Int32) -> String {
  let buf = StringBuilder()
  let border = if border < 0 { 0 } else { border }
  let total = self.size + 2 * border
  for ry = 0; ry < total; ry = ry + 1 {
    for rx = 0; rx < total; rx = rx + 1 {
      let x = rx - border
      let y = ry - border
      let dark = x >= 0 &&
        y >= 0 &&
        x < self.size &&
        y < self.size &&
        self.get_unsafe(x, y)
      buf.write_char(if dark { '#' } else { '.' })
    }
    if ry + 1 < total {
      buf.write_char('\n')
    }
  }
  buf.to_string()
}

///|
/// Parses `#`/`1`/`X` as dark and `.`/`0`/space as light, one row per line.
/// Leading and trailing blank lines are ignored; every remaining row must
/// have the same width and the result must be square.
pub fn Matrix::from_ascii(text : String) -> Matrix raise AztecError {
  let rows : Array[String] = []
  for raw in text.split("\n") {
    let line = raw.trim().to_owned()
    if line.length() == 0 {
      continue
    }
    rows.push(line)
  }
  let n = rows.length()
  if n == 0 {
    raise InvalidSymbolFormat("empty matrix text")
  }
  for y = 0; y < n; y = y + 1 {
    if rows[y].length() != n {
      raise InvalidSymbolFormat(
        "row \{y} has width \{rows[y].length()}, expected \{n}",
      )
    }
  }
  let m = Matrix::new(n)
  for y = 0; y < n; y = y + 1 {
    let row = rows[y].to_array()
    for x = 0; x < n; x = x + 1 {
      let c = row[x]
      if c == '#' || c == '1' || c == 'X' || c == 'x' {
        m.set(x, y)
      }
    }
  }
  m
}
