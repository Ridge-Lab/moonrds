///|
/// Resolve a 1-based `REFSXP` reference from R's document-wide reference table.
fn Reader::ref_target(self : Reader, code : Int32) -> RefTarget raise RError {
  let packed = code.reinterpret_as_uint() >> 8
  let index = if packed == 0 {
    self.word()
  } else {
    packed.reinterpret_as_int()
  }
  guard index > 0 && index <= self.refs.length() else {
    raise BadData(self.pos - 4, "unknown reference")
  }
  self.refs[index - 1]
}

///|
fn Reader::resolve_ref(self : Reader, code : Int32) -> Value raise RError {
  match self.ref_target(code) {
    RefSymbol(name) => value(Symbol(name))
    RefEnv(id) => value(EnvRef(id))
    RefExtPtr(id) => value(ExternalPtrRef(id))
    RefWeakRef(id) => value(WeakRefRef(id))
    RefPackage(names) => value(Environment(Package(names)))
    RefNamespace(names) => value(Environment(Namespace(names)))
    RefPersist(names) => value(Environment(Persist(names)))
  }
}

///|
/// Read a symbol or symbol reference (`SYMSXP` / `REFSXP`).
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
    match self.ref_target(code) {
      RefSymbol(name) => return name
      _ => raise BadData(self.pos - 4, "expected symbol reference")
    }
  }
  guard code == 1 else { raise BadData(self.pos - 4, "expected symbol") }
  guard self.text(depth + 1) is Some(name) && name != "" else {
    raise BadData(self.pos, "empty symbol")
  }
  if @utf8.encode(name[:]).length() > 10000 {
    raise Limit(self.pos, "symbol length")
  }
  self.refs.push(RefSymbol(name))
  name
}

///|
/// Read R's `InStringVec` payload used by `PACKAGESXP`, `NAMESPACESXP`, and `PERSISTSXP`.
fn Reader::string_vec(
  self : Reader,
  depth : Int32,
) -> Array[String?] raise RError {
  let placeholder = self.word()
  guard placeholder == 0 else {
    raise Unsupported(self.pos - 4, "named persistent string vector")
  }
  let n = self.read_length(4)
  [
    for _ in 0..<n => self.text(depth + 1)
  ]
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
