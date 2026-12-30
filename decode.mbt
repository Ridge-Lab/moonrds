///|
fn Reader::node(self : Reader, depth : Int32) -> Int32 raise RError {
  if depth > self.depth {
    raise Limit(self.pos, "nesting depth")
  }
  if self.nodes <= 0 {
    raise Limit(self.pos, "object count")
  }
  self.nodes -= 1
  self.word()
}

///|
fn Reader::count(self : Reader, n : Int32, width : Int32) -> Int32 raise RError {
  guard n >= 0 else { raise BadData(self.pos - 4, "negative length") }
  guard n <= self.elements else { raise Limit(self.pos, "element count") }
  guard n <= (self.data.length() - self.pos) / width else {
    raise BadData(self.pos, "impossible vector length")
  }
  self.elements -= n
  n
}

///|
/// Decode R's `ReadLENGTH` (32-bit length or `-1` followed by 64-bit `(hi, lo)`).
fn Reader::read_length(self : Reader, width : Int32) -> Int32 raise RError {
  let n = self.word()
  if n == -1 {
    let hi = self.word().reinterpret_as_uint().to_uint64()
    let lo = self.word().reinterpret_as_uint().to_uint64()
    let len = (hi << 32) | lo
    guard len <= self.elements.to_uint64() else {
      raise Limit(self.pos - 8, "element count")
    }
    let count = len.to_int()
    guard count <= (self.data.length() - self.pos) / width else {
      raise BadData(self.pos, "impossible vector length")
    }
    self.elements -= count
    return count
  }
  self.count(n, width)
}

///|
fn Reader::real(self : Reader) -> Real raise RError {
  let hi = self.word().reinterpret_as_uint().to_uint64()
  let lo = self.word().reinterpret_as_uint().to_uint64()
  real_bits((hi << 32) | lo)
}

///|
fn Reader::text(self : Reader, depth : Int32) -> String? raise RError {
  let flags = self.node(depth)
  guard (flags & 255) == 9 else {
    raise BadData(self.pos - 4, "expected CHARSXP")
  }
  let n = self.word()
  if n == -1 {
    if (flags & 512) != 0 {
      ignore(self.item(depth + 1))
    }
    return None
  }
  let raw = self.take(n)
  if (flags & 512) != 0 {
    ignore(self.item(depth + 1))
  }
  let gp = unpack_levels(flags)
  if (gp & 2) != 0 {
    raise Unsupported(self.pos - n, "byte-encoded string")
  }
  let latin = (gp & 4) != 0 ||
    (
      (gp & 72) == 0 &&
      (self.encoding == "latin1" || self.encoding == "ISO-8859-1")
    )
  if (gp & 72) == 0 &&
    !latin &&
    self.encoding != "" &&
    self.encoding.to_lower() != "utf-8" &&
    self.encoding.to_lower() != "utf8" {
    for byte in raw {
      if byte >= 128 {
        raise Unsupported(self.pos - n, "native encoding " + self.encoding)
      }
    }
  }
  for c in raw {
    if c == 0 {
      raise BadData(self.pos - n, "embedded NUL")
    }
    if c >= 128 && (gp & 64) != 0 {
      raise BadData(self.pos - n, "non-ASCII in ASCII string")
    }
  }
  if latin {
    let s = StringBuilder()
    for c in raw {
      s.write_char(c.to_char())
    }
    return Some(s.to_string())
  }
  let s = @utf8.decode(raw, ignore_bom=false) catch {
    _ => raise BadData(self.pos - n, "invalid UTF-8 string")
  }
  Some(s)
}

///|
fn Reader::item(self : Reader, depth : Int32) -> Value raise RError {
  let flags = self.node(depth)
  self.item_with_flags(flags, depth)
}

///|
fn Reader::item_with_flags(
  self : Reader,
  flags : Int32,
  depth : Int32,
) -> Value raise RError {
  let kind = flags & 255
  if kind == 255 {
    return self.resolve_ref(flags)
  }
  if flags == 254 || flags == 0 {
    return value(Null)
  }
  if flags == 1 {
    return value(Symbol(self.symbol_body(flags, depth)))
  }
  if flags == 242 {
    return value(Environment(Empty))
  }
  if flags == 241 {
    return value(Environment(Base))
  }
  if flags == 253 {
    return value(Environment(Global))
  }
  if flags == 250 {
    return value(Environment(BaseNamespace))
  }
  if flags == 251 {
    return value(MissingArg)
  }
  if flags == 252 {
    return value(UnboundValue)
  }
  if flags == 247 {
    let names = self.string_vec(depth + 1)
    self.refs.push(RefPersist(names))
    return value(Environment(Persist(names)))
  }
  if flags == 248 {
    let names = self.string_vec(depth + 1)
    self.refs.push(RefPackage(names))
    return value(Environment(Package(names)))
  }
  if flags == 249 {
    let names = self.string_vec(depth + 1)
    self.refs.push(RefNamespace(names))
    return value(Environment(Namespace(names)))
  }
  guard is_valid_flags(flags) else {
    raise Unsupported(self.pos - 4, "object with unsupported flags")
  }
  let levels = unpack_levels(flags)
  let object = (flags & 256) != 0
  let has_attr = (flags & 512) != 0
  let has_tag = (flags & 1024) != 0
  match kind {
    2 => return self.pair_body(flags, false, depth + 1)
    17 => return self.pair_body(flags, true, depth + 1)
    3 => {
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      let env = if has_tag { self.item(depth + 1) } else { value(Null) }
      let formals = self.item(depth + 1)
      let body = self.item(depth + 1)
      return value(Closure(env, formals, body), attrs~, object~, levels~)
    }
    4 => {
      guard !has_tag else {
        raise Unsupported(self.pos - 4, "tagged environment")
      }
      let locked = self.word() != 0
      let id = self.next_ref_obj
      self.next_ref_obj += 1
      self.refs.push(RefEnv(id))
      let enclos = self.item(depth + 1)
      let frame = self.item(depth + 1)
      let hashtab = self.item(depth + 1)
      let attrs = self.bindings(depth + 1)
      let mut has_class = false
      for (name, _) in attrs {
        if name == "class" {
          has_class = true
        }
      }
      return value(
        UserEnv(id, locked, enclos, frame, hashtab),
        attrs~,
        object=object || has_class,
        levels~,
      )
    }
    5 => {
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      let env = if has_tag { self.item(depth + 1) } else { value(Null) }
      let val = self.item(depth + 1)
      let expr = self.item(depth + 1)
      return value(Promise(env, val, expr), attrs~, object~, levels~)
    }
    6 => return self.call_body(flags, depth + 1)
    _ => ()
  }
  if has_tag {
    raise Unsupported(self.pos - 4, "tagged object")
  }
  match kind {
    7 | 8 => {
      let len = self.word()
      guard len >= 0 && len <= 255 else {
        raise BadData(self.pos - 4, "invalid primitive name length")
      }
      let name = @utf8.decode(self.take(len)) catch {
        _ => raise BadData(self.pos - len, "invalid primitive name")
      }
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      let data : Data = if kind == 7 { Special(name) } else { Builtin(name) }
      return value(data, attrs~, object~, levels~)
    }
    21 => {
      let (reps_len, body) = self.read_bc(depth + 1)
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      return value(Bytecode(reps_len, body), attrs~, object~, levels~)
    }
    22 => {
      let id = self.next_ref_obj
      self.next_ref_obj += 1
      self.refs.push(RefExtPtr(id))
      let prot = self.item(depth + 1)
      let tag = self.item(depth + 1)
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      return value(ExternalPtr(id, prot, tag), attrs~, object~, levels~)
    }
    23 => {
      let id = self.next_ref_obj
      self.next_ref_obj += 1
      self.refs.push(RefWeakRef(id))
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      return value(WeakRef(id), attrs~, object~, levels~)
    }
    25 => {
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      return value(S4, attrs~, object~, levels~)
    }
    238 => return self.altrep(depth + 1, flags)
    _ => ()
  }
  let width = match kind {
    10 | 13 | 16 | 19 | 20 => 4
    14 => 8
    15 => 16
    24 => 1
    _ => raise Unsupported(self.pos - 4, "R type \{kind}")
  }
  let n = self.read_length(width)
  let data = self.body(kind, n, depth)
  let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
  value(data, attrs~, object~, levels~)
}

///|
fn Reader::body(
  self : Reader,
  kind : Int32,
  n : Int32,
  depth : Int32,
) -> Data raise RError {
  match kind {
    10 =>
      Logicals(
        [
          for _ in 0..<n => {
            match self.word() {
              -2147483648 => None
              0 => Some(false)
              1 => Some(true)
              _ => raise BadData(self.pos - 4, "invalid logical")
            }
          }
        ],
      )
    13 =>
      Integers(
        [
          for _ in 0..<n => {
            let x = self.word()
            if x == -2147483648 {
              None
            } else {
              Some(x)
            }
          }
        ],
      )
    14 => Doubles([ for _ in 0..<n => self.real() ])
    15 => Complex([ for _ in 0..<n => (self.real(), self.real()) ])
    16 => Strings([ for _ in 0..<n => self.text(depth + 1) ])
    19 => List([ for _ in 0..<n => self.item(depth + 1) ])
    20 => Expression([ for _ in 0..<n => self.item(depth + 1) ])
    _ => Raw(self.take(n).to_owned())
  }
}

///|
/// Read one data object and reject additional trailing payloads.
pub fn read(input : Bytes, max~ : Limits = limits()) -> Value raise RError {
  let (r, h) = Reader::begin(input, max)
  guard !h.workspace else { raise Invalid("expected one RDS object") }
  let v = r.item(0)
  guard r.pos == r.data.length() else { raise BadData(r.pos, "trailing bytes") }
  v
}
