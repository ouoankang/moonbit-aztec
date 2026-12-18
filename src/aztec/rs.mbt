// Reed-Solomon encoding and decoding over an arbitrary Aztec field.
//
// Codeword orientation follows ZXing's convention: a block is an array whose
// first element is the highest-degree coefficient, and polynomials built while
// decoding (error locator, error evaluator) are stored ascending (constant
// term first). Mixing the two orders gives answers that are still field
// elements and therefore silently wrong; the helper names say which is which.
//
// Decoding is Berlekamp-Massey, Chien search, Forney. The generator base is 1
// for every Aztec field, so the k-th syndrome is r(a^(k+1)).

///|
/// Evaluates a descending-order codeword block at `x` (Horner).
fn poly_eval_desc(field : Field, coeffs : Array[Int32], x : Int32) -> Int32 {
  let mut acc = 0
  for i = 0; i < coeffs.length(); i = i + 1 {
    acc = field.mul(acc, x) ^ coeffs[i]
  }
  acc
}

///|
/// Evaluates an ascending-order polynomial at `x` (constant term first).
fn poly_eval_asc(field : Field, coeffs : Array[Int32], x : Int32) -> Int32 {
  let mut acc = 0
  let mut i = coeffs.length() - 1
  while i >= 0 {
    acc = field.mul(acc, x) ^ coeffs[i]
    i = i - 1
  }
  acc
}

///|
/// Generator polynomial roots are a^1 .. a^ec. Returned **descending**
/// (leading 1 first), so synthetic division can consume it directly.
fn generator_desc(field : Field, ec_count : Int32) -> Array[Int32] {
  // Ascending first: g[0] is the constant term.
  let mut g : Array[Int32] = [1]
  for i = 1; i <= ec_count; i = i + 1 {
    let root = field.exp_of(i)
    let next : Array[Int32] = Array::make(g.length() + 1, 0)
    // Multiply by (x + root) in characteristic two.
    for j = 0; j < g.length(); j = j + 1 {
      next[j] = next[j] ^ field.mul(g[j], root)
      next[j + 1] = next[j + 1] ^ g[j]
    }
    g = next
  }
  let desc : Array[Int32] = Array::make(g.length(), 0)
  for i = 0; i < g.length(); i = i + 1 {
    desc[i] = g[g.length() - 1 - i]
  }
  desc
}

///|
/// Systematic encoding: returns `data` followed by `ec_count` check words.
///
/// Throws if `ec_count` is not in `1..(size-1)`, because a zero or oversized
/// check block cannot describe a Reed-Solomon code.
pub fn rs_encode(
  data : Array[Int32],
  ec_count : Int32,
  field : Field,
) -> Array[Int32] raise AztecError {
  let n = data.length()
  if ec_count <= 0 || ec_count >= field.size - 1 {
    raise InvalidParameter("rs.ec_count", "\{ec_count}")
  }
  for i = 0; i < n; i = i + 1 {
    if data[i] < 0 || data[i] >= field.size {
      raise InvalidParameter("rs.data", "word \{data[i]} out of field range")
    }
  }
  let gen = generator_desc(field, ec_count)
  let work = Array::make(n + ec_count, 0)
  for i = 0; i < n; i = i + 1 {
    work[i] = data[i]
  }
  for i = 0; i < n; i = i + 1 {
    let coef = work[i]
    if coef != 0 {
      for j = 1; j <= ec_count; j = j + 1 {
        work[i + j] = work[i + j] ^ field.mul(coef, gen[j])
      }
    }
  }
  let out = Array::make(n + ec_count, 0)
  for i = 0; i < n; i = i + 1 {
    out[i] = data[i]
  }
  for i = 0; i < ec_count; i = i + 1 {
    out[n + i] = work[n + i]
  }
  out
}

///|
/// Syndromes `S_k = r(a^(k+1))` for k in 0..<ec_count.
fn syndromes(
  field : Field,
  words : Array[Int32],
  ec_count : Int32,
) -> Array[Int32] {
  let s = Array::make(ec_count, 0)
  for k = 0; k < ec_count; k = k + 1 {
    s[k] = poly_eval_desc(field, words, field.exp_of(k + 1))
  }
  s
}

///|
/// Decodes a received block in place semantics: returns corrected words and
/// the number of corrected symbols.
///
/// Raises `UncorrectableError` when the error locator degree exceeds the
/// budget, the roots do not all lie in the field, or the corrected block
/// still fails the syndrome check. Silent miscorrection is the thing this
/// function is built to avoid making easy.
pub fn rs_decode(
  received : Array[Int32],
  ec_count : Int32,
  field : Field,
) -> (Array[Int32], Int32) raise AztecError {
  let n = received.length()
  if ec_count <= 0 || ec_count >= n {
    raise InvalidParameter("rs.ec_count", "\{ec_count}")
  }
  for i = 0; i < n; i = i + 1 {
    if received[i] < 0 || received[i] >= field.size {
      raise InvalidParameter(
        "rs.data",
        "word \{received[i]} out of field range",
      )
    }
  }
  let out = received.copy()
  let s = syndromes(field, out, ec_count)
  let mut all_zero = true
  for k = 0; k < ec_count; k = k + 1 {
    if s[k] != 0 {
      all_zero = false
    }
  }
  if all_zero {
    return (out, 0)
  }
  // Berlekamp-Massey: C(x) = 1 + c[1]x + ... is the error locator.
  let c = Array::make(ec_count + 1, 0)
  c[0] = 1
  let mut b = Array::make(ec_count + 1, 0)
  b[0] = 1
  let mut l = 0
  let mut m = 1
  let mut bb = 1
  for k = 0; k < ec_count; k = k + 1 {
    let mut d = s[k]
    for i = 1; i <= l; i = i + 1 {
      if i <= k {
        d = d ^ field.mul(c[i], s[k - i])
      }
    }
    if d == 0 {
      m = m + 1
    } else {
      let coef = field.mul(d, field.inv(bb))
      let t = c.copy()
      for i = 0; i + m <= ec_count; i = i + 1 {
        c[i + m] = c[i + m] ^ field.mul(coef, b[i])
      }
      if 2 * l <= k {
        l = k + 1 - l
        b = t
        bb = d
        m = 1
      } else {
        m = m + 1
      }
    }
  }
  if l > ec_count / 2 || l == 0 {
    raise UncorrectableError
  }
  // Chien search: index p in the block has locator X = a^(n-1-p). Its inverse
  // is a root of C(x).
  let positions : Array[Int32] = []
  for p = 0; p < n; p = p + 1 {
    let x = field.exp_of(n - 1 - p)
    let inv_x = field.inv(x)
    let mut value = 0
    let mut xp = 1
    for i = 0; i <= l; i = i + 1 {
      value = value ^ field.mul(c[i], xp)
      xp = field.mul(xp, inv_x)
    }
    if value == 0 {
      positions.push(p)
    }
  }
  if positions.length() != l {
    raise UncorrectableError
  }
  // Error evaluator: Omega(x) = S(x) * C(x) mod x^ec, both ascending.
  let omega = Array::make(ec_count, 0)
  for i = 0; i < ec_count; i = i + 1 {
    let mut v = 0
    for j = 0; j <= i; j = j + 1 {
      v = v ^ field.mul(s[j], c[i - j])
    }
    omega[i] = v
  }
  // Forney, generator base 1: e = Omega(X^-1) / C'(X^-1). In characteristic
  // two only odd-index terms survive in the formal derivative.
  let mut corrected = 0
  for pi = 0; pi < positions.length(); pi = pi + 1 {
    let p = positions[pi]
    let x = field.exp_of(n - 1 - p)
    let inv_x = field.inv(x)
    let num = poly_eval_asc(field, omega, inv_x)
    let inv_x2 = field.mul(inv_x, inv_x)
    let mut den = 0
    let mut xp = 1
    let mut i = 1
    while i <= l {
      den = den ^ field.mul(c[i], xp)
      xp = field.mul(xp, inv_x2)
      i = i + 2
    }
    if den == 0 {
      raise UncorrectableError
    }
    out[p] = out[p] ^ field.mul(num, field.inv(den))
    corrected = corrected + 1
  }
  let verify = syndromes(field, out, ec_count)
  for k = 0; k < ec_count; k = k + 1 {
    if verify[k] != 0 {
      raise UncorrectableError
    }
  }
  (out, corrected)
}
