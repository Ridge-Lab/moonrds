///|
/// Only symbols can be shared in the data-only profile. The table is
/// document-wide, including ALTREP descriptors and workspace bindings.
fn Reader::symbol(self : Reader, depth : Int32) -> String raise RError {
  self.symbol_body(self.node(depth), depth)
}

///|
fn Reader::symbol_body(
  self : Reader,
  code : Int32,
  depth : Int32,
) -> String raise RError {
  if (code & 255) == 255 {
    let packed = code.reinterpret_as_uint() >> 8
    let index = if packed == 0 {
      self.word()
    } else {
      packed.reinterpret_as_int()
    }
    guard index > 0 && index <= self.refs.length() else {
      raise BadData(self.pos - 4, "unknown symbol reference")
    }
    return self.refs[index - 1]
  }
  guard code == 1 else { raise BadData(self.pos - 4, "expected symbol") }
  guard self.text(depth + 1) is Some(name) && name != "" else {
    raise BadData(self.pos, "empty symbol")
  }
  if @utf8.encode(name[:]).length() > 10000 {
    raise Limit(self.pos, "symbol length")
  }
  self.refs.push(name)
  name
}

///|
/// Walk the pairlist spine iteratively. Columns count against the node
/// budget, but a wide data frame does not consume the call stack.
fn Reader::bindings(
  self : Reader,
  depth : Int32,
) -> Array[(String, Value)] raise RError {
  let out = []
  while true {
    let code = self.node(depth)
    if code == 254 {
      break
    }
    guard code == 1026 else {
      raise BadData(self.pos - 4, "expected tagged pairlist")
    }
    let key = self.symbol(depth + 1)
    let val = self.item(depth + 1)
    out.push((key, val))
  }
  out
}

///|
/// Read a save() workspace without installing any names in an environment.
pub fn load(
  input : Bytes,
  max~ : Limits = limits(),
) -> Array[(String, Value)] raise RError {
  let (r, h) = Reader::begin(input, max)
  guard h.workspace else { raise Invalid("expected an RData workspace") }
  let entries = r.bindings(0)
  guard r.pos == r.data.length() else {
    raise BadData(r.pos, "trailing workspace data")
  }
  entries
}
