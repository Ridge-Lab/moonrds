///|
/// R serializes ALTREP as a class descriptor, state and attribute list.
/// Expand base sequences only after checking the logical size. Counting
/// physical bytes alone cannot protect a reader from a billion-row range.
fn Reader::sequence(
  self : Reader,
  state : Data,
  integer : Bool,
) -> Data raise RError {
  let (n, start, step) = match state {
    Doubles([Number(n), Number(start), Number(step)]) => (n, start, step)
    Integers([Some(n), Some(start), Some(step)]) =>
      (n.to_double(), start.to_double(), step.to_double())
    _ => raise BadData(self.pos, "malformed ALTREP sequence state")
  }
  guard n.is_finite() &&
    n >= 0.0 &&
    n.trunc() == n &&
    start.is_finite() &&
    (step == 1.0 || step == -1.0) else {
    raise BadData(self.pos, "invalid sequence parameters")
  }
  guard n <= self.elements.to_double() else {
    raise Limit(self.pos, "expanded ALTREP length")
  }
  self.elements -= n.to_int()
  if integer {
    let end = start + (n - 1.0) * step
    guard start.trunc() == start &&
      start >= -2147483647.0 &&
      start <= 2147483647.0 &&
      (n == 0.0 || (end >= -2147483647.0 && end <= 2147483647.0)) else {
      raise BadData(self.pos, "integer range overflow")
    }
    Integers(
      [
        for i in 0..<n.to_int() => Some(start.to_int() + i * step.to_int())
      ],
    )
  } else {
    Doubles([ for i in 0..<n.to_int() => Number(start + i.to_double() * step) ])
  }
}

///|
/// Materialize known base R ALTREP encodings into ordinary vectors; preserve
/// custom or non-base ALTREP descriptors losslessly as `Data::Altrep` so they
/// round-trip back to R.
fn Reader::altrep(
  self : Reader,
  depth : Int32,
  flags : Int32,
) -> Value raise RError {
  let info = self.item(depth)
  let state = self.item(depth)
  let attrs = self.bindings(depth)
  let object = (flags & 256) != 0
  let levels = unpack_levels(flags)
  let base_spec : (String, Int32)? = match info.data {
    Pairlist(
      [
        { car: { data: Symbol(cls), .. }, .. },
        { car: { data: Symbol("base"), .. }, .. },
        { car: { data: Integers([Some(code)]), .. }, .. },
      ],
      { data: Null, .. },
    ) => Some((cls, code))
    _ => None
  }
  let data : Data = match base_spec {
    Some(("compact_intseq", 13)) => self.sequence(state.data, true)
    Some(("compact_realseq", 14)) => self.sequence(state.data, false)
    Some(("deferred_string", 16)) =>
      match state.data {
        Pairlist(
          [{ car: { data: Integers(nums), .. }, .. }],
          { data: Integers([Some(0)]), .. },
        ) => {
          guard nums.length() <= self.elements else {
            raise Limit(self.pos, "deferred strings")
          }
          self.elements -= nums.length()
          Strings(nums.map(fn(x) { x.map(fn(i) { i.to_string() }) }))
        }
        _ => Altrep(info, state)
      }
    Some(
      (
        "wrap_real"
        | "wrap_integer"
        | "wrap_string"
        | "wrap_logical"
        | "wrap_complex"
        | "wrap_raw",
        code,
      ),
    ) =>
      match state.data {
        Pairlist([{ car: body, .. }], { data: Integers(_), .. }) =>
          match (code, body.data) {
            (14, Doubles(_))
            | (13, Integers(_))
            | (16, Strings(_))
            | (10, Logicals(_))
            | (15, Complex(_))
            | (24, Raw(_)) => body.data
            _ => raise BadData(self.pos, "wrapper type mismatch")
          }
        _ => raise BadData(self.pos, "wrapper state")
      }
    _ => Altrep(info, state)
  }
  value(data, attrs~, object~, levels~)
}
