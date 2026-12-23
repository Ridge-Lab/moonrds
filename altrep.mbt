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
fn Reader::pair(self : Reader, depth : Int32) -> Unit raise RError {
  guard self.node(depth) == 2 else {
    raise BadData(self.pos - 4, "expected ALTREP pair")
  }
}

///|
fn Reader::altrep(
  self : Reader,
  depth : Int32,
  flags : Int32,
) -> Value raise RError {
  self.pair(depth)
  let cls = self.symbol(depth + 1)
  self.pair(depth)
  let namespace_name = self.symbol(depth + 1)
  self.pair(depth)
  let ty = self.item(depth + 1)
  guard namespace_name == "base" &&
    self.node(depth) == 254 &&
    ty.data is Integers([Some(code)]) else {
    raise Unsupported(self.pos, "non-base or malformed ALTREP")
  }
  let data : Data = match (cls, code) {
    ("compact_intseq", 13) | ("compact_realseq", 14) =>
      self.sequence(self.item(depth + 1).data, code == 13)
    ("deferred_string", 16) => {
      self.pair(depth)
      let source = self.item(depth + 1)
      let state = self.item(depth + 1)
      guard state.data is Integers([Some(0)]) && source.data is Integers(nums) else {
        raise Unsupported(
          self.pos,
          "deferred string conversion requires R formatting",
        )
      }
      guard nums.length() <= self.elements else {
        raise Limit(self.pos, "deferred strings")
      }
      self.elements -= nums.length()
      Strings(nums.map(fn(x) { x.map(fn(i) { i.to_string() }) }))
    }
    ("wrap_real", 14)
    | ("wrap_integer", 13)
    | ("wrap_string", 16)
    | ("wrap_logical", 10)
    | ("wrap_complex", 15)
    | ("wrap_raw", 24) => {
      self.pair(depth)
      let body = self.item(depth + 1)
      let info = self.item(depth + 1)
      guard info.data is Integers(_) else {
        raise BadData(self.pos, "wrapper state")
      }
      match (code, body.data) {
        (14, Doubles(_))
        | (13, Integers(_))
        | (16, Strings(_))
        | (10, Logicals(_))
        | (15, Complex(_))
        | (24, Raw(_)) => body.data
        _ => raise BadData(self.pos, "wrapper type mismatch")
      }
    }
    _ => raise Unsupported(self.pos, "ALTREP class \{cls}")
  }
  let attrs = self.bindings(depth)
  value(data, attrs~, object=(flags & 256) != 0)
}
