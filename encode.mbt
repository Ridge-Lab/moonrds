///|
priv struct Writer {
  buf : @buffer.Buffer
  refs : Map[String, Int32]
}

///|
fn Writer::text(self : Writer, s : String?) -> Unit raise RError {
  let b = self.buf
  guard s is Some(str) else {
    b.write_int_be(9)
    b.write_int_be(-1)
    return
  }
  guard !str.contains("\u0000") else { raise Invalid("embedded NUL in string") }
  let bytes = @utf8.encode(str[:])
  b.write_int_be(if bytes.length() == str.length() { 0x40009 } else { 0x8009 })
  b.write_int_be(bytes.length())
  b.write_bytesview(bytes[:])
}

///|
fn Writer::symbol(self : Writer, name : String) -> Unit raise RError {
  guard name != "" && @utf8.encode(name[:]).length() <= 10000 else {
    raise Invalid("symbol must be 1..10000 bytes")
  }
  match self.refs.get(name) {
    Some(i) =>
      if i <= 0xffffff {
        self.buf.write_int_be((i << 8) | 255)
      } else {
        self.buf.write_int_be(255)
        self.buf.write_int_be(i)
      }
    None => {
      self.buf.write_int_be(1)
      self.text(Some(name))
      self.refs[name] = self.refs.length() + 1
    }
  }
}

///|
fn Writer::bindings(
  self : Writer,
  entries : Array[(String, Value)],
  depth : Int32,
) -> Unit raise RError {
  for (name, val) in entries {
    self.buf.write_int_be(1026)
    self.symbol(name)
    self.item(val, depth + 1)
  }
  self.buf.write_int_be(254)
}

///|
fn Writer::number(self : Writer, x : Real) -> Unit {
  match x {
    Missing => self.buf.write_uint64_be(0x7ff00000000007a2UL)
    Number(d) =>
      if d.is_nan() {
        self.buf.write_uint64_be(0x7ff8000000000000UL)
      } else {
        self.buf.write_double_be(d)
      }
  }
}

///|
fn Writer::item(self : Writer, v : Value, depth : Int32) -> Unit raise RError {
  guard depth <= 96 else { raise Invalid("object too deep or cyclic") }
  let b = self.buf
  let tag = match v.data {
    Null => {
      guard !v.object && v.attrs.is_empty() else {
        raise Invalid("NULL cannot have attributes")
      }
      b.write_int_be(254)
      return
    }
    Symbol(name) => {
      guard !v.object && v.attrs.is_empty() else {
        raise Invalid("symbol attributes")
      }
      self.symbol(name)
      return
    }
    Environment(marker) => {
      guard !v.object && v.attrs.is_empty() else {
        raise Invalid("environment attributes")
      }
      b.write_int_be(
        match marker {
          Global => 253
          Base => 241
          Empty => 242
          BaseNamespace => 250
        },
      )
      return
    }
    Call(head, args) => {
      b.write_int_be(
        6 +
        (if v.object { 256 } else { 0 }) +
        (if v.attrs.is_empty() { 0 } else { 512 }),
      )
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      self.item(head, depth + 1)
      for (label, arg) in args {
        match label {
          Some(s) => {
            b.write_int_be(1026)
            self.symbol(s)
          }
          None => b.write_int_be(2)
        }
        self.item(arg, depth + 1)
      }
      b.write_int_be(254)
      return
    }
    Logicals(_) => 10
    Integers(_) => 13
    Doubles(_) => 14
    Complex(_) => 15
    Strings(_) => 16
    List(_) => 19
    Raw(_) => 24
  }
  b.write_int_be(
    tag +
    (if v.object { 256 } else { 0 }) +
    (if v.attrs.is_empty() { 0 } else { 512 }),
  )
  b.write_int_be(v.length())
  match v.data {
    Null | Symbol(_) | Environment(_) | Call(_, _) => ()
    Logicals(a) =>
      for x in a {
        b.write_int_be(
          match x {
            None => -2147483648
            Some(false) => 0
            Some(true) => 1
          },
        )
      }
    Integers(a) =>
      for x in a {
        guard x != Some(-2147483648) else {
          raise Invalid("INT_MIN is reserved for NA_integer_")
        }
        b.write_int_be(x.unwrap_or(-2147483648))
      }
    Doubles(a) =>
      for x in a {
        self.number(x)
      }
    Complex(a) =>
      for (re, im) in a {
        self.number(re)
        self.number(im)
      }
    Raw(bytes) => b.write_bytesview(bytes[:])
    Strings(a) =>
      for x in a {
        self.text(x)
      }
    List(a) =>
      for x in a {
        self.item(x, depth + 1)
      }
  }
  if !v.attrs.is_empty() {
    self.bindings(v.attrs, depth + 1)
  }
}

///|
fn Writer::finish(self : Writer, gzip : Bool) -> Bytes {
  let out = self.buf.to_bytes()
  if gzip {
    @gzip.compress(out[:])
  } else {
    out
  }
}

///|
/// Write a portable XDR stream for R's readRDS().
pub fn write(
  v : Value,
  version~ : Int32 = 3,
  gzip~ : Bool = true,
) -> Bytes raise RError {
  let w : Writer = { buf: @buffer.Buffer(), refs: {}, }
  write_header(w.buf, version, false)
  w.item(v, 0)
  w.finish(gzip)
}

///|
/// Serialize named objects for R's load(). No R code is evaluated.
pub fn save(
  entries : Array[(String, Value)],
  version~ : Int32 = 3,
  gzip~ : Bool = true,
) -> Bytes raise RError {
  let w : Writer = { buf: @buffer.Buffer(), refs: {}, }
  write_header(w.buf, version, true)
  w.bindings(entries, 0)
  w.finish(gzip)
}

///|
fn write_header(
  buf : @buffer.Buffer,
  version : Int32,
  workspace : Bool,
) -> Unit raise RError {
  guard version == 2 || version == 3 else {
    raise Invalid("version must be 2 or 3")
  }
  if workspace {
    buf.write_bytesview(if version == 2 { b"RDX2\n" } else { b"RDX3\n" })
  }
  buf.write_bytesview(b"X\n")
  buf.write_int_be(version)
  // A non-R producer: do not invent an R installation version.
  buf.write_int_be(0)
  buf.write_int_be(if version == 2 { 0x020300 } else { 0x030500 })
  if version == 3 {
    buf.write_int_be(5)
    buf.write_bytesview(b"UTF-8")
  }
}
