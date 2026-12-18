// Error type shared by the Aztec encoder and decoder.
//
// Every failure path in the library returns one of these through `raise`.
// Messages are stable enough to be matched by callers who only need to tell
// "bad input" apart from "this symbol is unreadable".

///|
pub suberror AztecError {
  InvalidParameter(String, String)
  DataTooLarge(Int32)
  InvalidSymbolFormat(String)
  UncorrectableError
}

///|
/// Human-readable message for an error value, useful for CLIs and logs where
/// matching on constructors (which requires the defining package) is awkward.
pub fn error_message(e : AztecError) -> String {
  match e {
    InvalidParameter(what, detail) => "invalid \{what}: \{detail}"
    DataTooLarge(bits) =>
      "data too large for an Aztec symbol (\{bits} bits before stuffing)"
    InvalidSymbolFormat(detail) => "invalid symbol: \{detail}"
    UncorrectableError => "too many errors to correct"
  }
}
