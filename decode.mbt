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
  guard n >= 0 else {
    raise Unsupported(self.pos - 4, "long vector or negative length")
  }
  guard n <= self.elements else { raise Limit(self.pos, "element count") }
  guard n <= (self.data.length() - self.pos) / width else {
    raise BadData(self.pos, "impossible vector length")
  }
  self.elements -= n
  n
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
    return None
  }
  let raw = self.take(n)
  let gp = flags >> 12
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
  let kind = flags & 255
  if flags == 254 {
    return value(Null)
  }
  if flags == 1 || kind == 255 {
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
  guard flags >= 0 && flags < 2048 else {
    raise Unsupported(self.pos - 4, "object with unsupported flags")
  }
  if (flags & 1024) != 0 {
    raise Unsupported(self.pos - 4, "tagged object")
  }
  if kind == 6 {
    return self.call_body(flags, depth + 1)
  }
  if kind == 238 {
    return self.altrep(depth + 1, flags)
  }
  let width = match kind {
    10 | 13 | 16 | 19 => 4
    14 => 8
    15 => 16
    24 => 1
    _ => raise Unsupported(self.pos - 4, "R type \{kind}")
  }
  let n = self.count(self.word(), width)
  let data = self.body(kind, n, depth)
  let attrs = if (flags & 512) != 0 { self.bindings(depth + 1) } else { [] }
  value(data, attrs~, object=(flags & 256) != 0)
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
