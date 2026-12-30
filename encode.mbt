///|
priv struct Writer {
  buf : @buffer.Buffer
  mut next_ref : Int32
  sym_refs : Map[String, Int32]
  env_refs : Map[Int32, Int32]
  extptr_refs : Map[Int32, Int32]
  weakref_refs : Map[Int32, Int32]
  pkg_refs : Map[String, Int32]
  ns_refs : Map[String, Int32]
  persist_refs : Map[String, Int32]
}

///|
fn Writer::new() -> Writer {
  {
    buf: @buffer.Buffer(),
    next_ref: 1,
    sym_refs: {},
    env_refs: {},
    extptr_refs: {},
    weakref_refs: {},
    pkg_refs: {},
    ns_refs: {},
    persist_refs: {},
  }
}

///|
fn Writer::alloc_ref(self : Writer) -> Int32 {
  let id = self.next_ref
  self.next_ref += 1
  id
}

///|
fn Writer::write_ref(self : Writer, i : Int32) -> Unit {
  if i <= 0xffffff {
    self.buf.write_int_be((i << 8) | 255)
  } else {
    self.buf.write_int_be(255)
    self.buf.write_int_be(i)
  }
}

///|
fn string_vec_key(names : Array[String?]) -> String {
  let sb = StringBuilder()
  sb.write_string(names.length().to_string())
  sb.write_char(':')
  for x in names {
    match x {
      None => sb.write_string("N;")
      Some(s) => {
        sb.write_char('S')
        sb.write_string(s.length().to_string())
        sb.write_char(':')
        sb.write_string(s)
        sb.write_char(';')
      }
    }
  }
  sb.to_string()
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
fn Writer::string_vec(
  self : Writer,
  names : Array[String?],
) -> Unit raise RError {
  self.buf.write_int_be(0)
  self.buf.write_int_be(names.length())
  for s in names {
    self.text(s)
  }
}

///|
fn Writer::symbol(self : Writer, name : String) -> Unit raise RError {
  guard name != "" && @utf8.encode(name[:]).length() <= 10000 else {
    raise Invalid("symbol must be 1..10000 bytes")
  }
  match self.sym_refs.get(name) {
    Some(i) => self.write_ref(i)
    None => {
      self.buf.write_int_be(1)
      self.text(Some(name))
      self.sym_refs[name] = self.alloc_ref()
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
fn Writer::write_bc_lang(
  self : Writer,
  node : BcLang,
  depth : Int32,
) -> Unit raise RError {
  guard depth <= 96 else { raise Invalid("object too deep or cyclic") }
  let b = self.buf
  match node {
    BcValue(v) => {
      b.write_int_be(0)
      self.item(v, depth + 1)
    }
    BcRepRef(idx) => {
      b.write_int_be(243)
      b.write_int_be(idx)
    }
    BcRepDef(pos, inner) => {
      b.write_int_be(244)
      b.write_int_be(pos)
      self.write_bc_lang(inner, depth + 1)
    }
    BcNode(is_lang, attrs, tag, car, cdr) => {
      let kind = if is_lang {
        if attrs.is_empty() {
          6
        } else {
          240
        }
      } else if attrs.is_empty() {
        2
      } else {
        239
      }
      b.write_int_be(kind)
      if !attrs.is_empty() {
        self.bindings(attrs, depth + 1)
      }
      self.item(tag, depth + 1)
      self.write_bc_lang(car, depth + 1)
      self.write_bc_lang(cdr, depth + 1)
    }
  }
}

///|
fn Writer::write_bc1(
  self : Writer,
  body : BcBody,
  depth : Int32,
) -> Unit raise RError {
  guard depth <= 96 else { raise Invalid("object too deep or cyclic") }
  let b = self.buf
  self.item(body.code, depth + 1)
  b.write_int_be(body.consts.length())
  for entry in body.consts {
    match entry {
      BcCode(sub) => {
        b.write_int_be(21)
        self.write_bc1(sub, depth + 1)
      }
      BcLang(node) => self.write_bc_lang(node, depth + 1)
      BcItem(ctype, val) => {
        b.write_int_be(ctype)
        self.item(val, depth + 1)
      }
    }
  }
}

///|
fn Writer::write_pairlist(
  self : Writer,
  v : Value,
  items : Array[PairItem],
  cdr : Value,
  is_dots : Bool,
  depth : Int32,
) -> Unit raise RError {
  guard !items.is_empty() else { raise Invalid("empty pairlist") }
  let b = self.buf
  for i, item in items {
    let kind = if i == 0 && is_dots { 17 } else { 2 }
    let node_attrs = if i == 0 { v.attrs } else { item.attrs }
    let node_object = if i == 0 { v.object } else { item.object }
    let node_levels = if i == 0 { v.levels } else { item.levels }
    let has_tag = !(item.tag.data is Null)
    b.write_int_be(
      pack_flags(
        kind,
        node_levels,
        node_object,
        !node_attrs.is_empty(),
        has_tag,
      ),
    )
    if !node_attrs.is_empty() {
      self.bindings(node_attrs, depth + 1)
    }
    if has_tag {
      self.item(item.tag, depth + 1)
    }
    self.item(item.car, depth + 1)
  }
  self.item(cdr, depth + 1)
}

///|
fn Writer::item(self : Writer, v : Value, depth : Int32) -> Unit raise RError {
  guard depth <= 96 else { raise Invalid("object too deep or cyclic") }
  let b = self.buf
  let tag = match v.data {
    Null => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("NULL cannot have attributes or flags")
      }
      b.write_int_be(254)
      return
    }
    Symbol(name) => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("symbol attributes")
      }
      self.symbol(name)
      return
    }
    MissingArg => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("missing argument cannot have attributes")
      }
      b.write_int_be(251)
      return
    }
    UnboundValue => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("unbound value cannot have attributes")
      }
      b.write_int_be(252)
      return
    }
    Environment(marker) => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("environment marker attributes")
      }
      match marker {
        Global => b.write_int_be(253)
        Base => b.write_int_be(241)
        Empty => b.write_int_be(242)
        BaseNamespace => b.write_int_be(250)
        Package(names) => {
          let key = string_vec_key(names)
          match self.pkg_refs.get(key) {
            Some(i) => self.write_ref(i)
            None => {
              self.pkg_refs[key] = self.alloc_ref()
              b.write_int_be(248)
              self.string_vec(names)
            }
          }
        }
        Namespace(names) => {
          let key = string_vec_key(names)
          match self.ns_refs.get(key) {
            Some(i) => self.write_ref(i)
            None => {
              self.ns_refs[key] = self.alloc_ref()
              b.write_int_be(249)
              self.string_vec(names)
            }
          }
        }
        Persist(names) => {
          let key = string_vec_key(names)
          match self.persist_refs.get(key) {
            Some(i) => self.write_ref(i)
            None => {
              self.persist_refs[key] = self.alloc_ref()
              b.write_int_be(247)
              self.string_vec(names)
            }
          }
        }
      }
      return
    }
    EnvRef(id) => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("environment reference cannot have attributes")
      }
      guard self.env_refs.get(id) is Some(ref_id) else {
        raise Invalid("unknown environment reference \{id}")
      }
      self.write_ref(ref_id)
      return
    }
    ExternalPtrRef(id) => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("external pointer reference cannot have attributes")
      }
      guard self.extptr_refs.get(id) is Some(ref_id) else {
        raise Invalid("unknown external pointer reference \{id}")
      }
      self.write_ref(ref_id)
      return
    }
    WeakRefRef(id) => {
      guard !v.object && v.attrs.is_empty() && v.levels == 0 else {
        raise Invalid("weak reference alias cannot have attributes")
      }
      guard self.weakref_refs.get(id) is Some(ref_id) else {
        raise Invalid("unknown weak reference \{id}")
      }
      self.write_ref(ref_id)
      return
    }
    UserEnv(id, locked, enclos, frame, hashtab) => {
      b.write_int_be(
        pack_flags(4, v.levels & S4_OBJECT_MASK, false, false, false),
      )
      self.env_refs[id] = self.alloc_ref()
      b.write_int_be(if locked { 1 } else { 0 })
      self.item(enclos, depth + 1)
      self.item(frame, depth + 1)
      self.item(hashtab, depth + 1)
      self.bindings(v.attrs, depth + 1)
      return
    }
    Closure(env, formals, body) => {
      b.write_int_be(
        pack_flags(3, v.levels, v.object, !v.attrs.is_empty(), true),
      )
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      self.item(env, depth + 1)
      self.item(formals, depth + 1)
      self.item(body, depth + 1)
      return
    }
    Promise(env, val, expr) => {
      let has_tag = !(env.data is Null)
      b.write_int_be(
        pack_flags(5, v.levels, v.object, !v.attrs.is_empty(), has_tag),
      )
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      if has_tag {
        self.item(env, depth + 1)
      }
      self.item(val, depth + 1)
      self.item(expr, depth + 1)
      return
    }
    Pairlist(items, cdr) => {
      self.write_pairlist(v, items, cdr, false, depth)
      return
    }
    Dots(items, cdr) => {
      self.write_pairlist(v, items, cdr, true, depth)
      return
    }
    Call(head, args) => {
      b.write_int_be(
        pack_flags(6, v.levels, v.object, !v.attrs.is_empty(), false),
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
    Special(name) | Builtin(name) => {
      let bytes = @utf8.encode(name[:])
      guard bytes.length() <= 255 else {
        raise Invalid("primitive name exceeds 255 bytes")
      }
      let kind = if v.data is Special(_) { 7 } else { 8 }
      b.write_int_be(
        pack_flags(kind, v.levels, v.object, !v.attrs.is_empty(), false),
      )
      b.write_int_be(bytes.length())
      b.write_bytesview(bytes[:])
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      return
    }
    Bytecode(reps_len, body) => {
      guard reps_len >= 0 else { raise Invalid("negative bytecode reps size") }
      b.write_int_be(
        pack_flags(21, v.levels, v.object, !v.attrs.is_empty(), false),
      )
      b.write_int_be(reps_len)
      self.write_bc1(body, depth + 1)
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      return
    }
    ExternalPtr(id, prot, tag_val) => {
      b.write_int_be(
        pack_flags(22, v.levels, v.object, !v.attrs.is_empty(), false),
      )
      self.extptr_refs[id] = self.alloc_ref()
      self.item(prot, depth + 1)
      self.item(tag_val, depth + 1)
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      return
    }
    WeakRef(id) => {
      b.write_int_be(
        pack_flags(23, v.levels, v.object, !v.attrs.is_empty(), false),
      )
      self.weakref_refs[id] = self.alloc_ref()
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      return
    }
    S4 => {
      b.write_int_be(
        pack_flags(25, v.levels, v.object, !v.attrs.is_empty(), false),
      )
      if !v.attrs.is_empty() {
        self.bindings(v.attrs, depth + 1)
      }
      return
    }
    Altrep(info, state) => {
      b.write_int_be(pack_flags(238, v.levels, v.object, false, false))
      self.item(info, depth + 1)
      self.item(state, depth + 1)
      self.bindings(v.attrs, depth + 1)
      return
    }
    Logicals(_) => 10
    Integers(_) => 13
    Doubles(_) => 14
    Complex(_) => 15
    Strings(_) => 16
    List(_) => 19
    Expression(_) => 20
    Raw(_) => 24
  }
  b.write_int_be(
    pack_flags(tag, v.levels, v.object, !v.attrs.is_empty(), false),
  )
  b.write_int_be(v.length())
  match v.data {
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
    List(a) | Expression(a) =>
      for x in a {
        self.item(x, depth + 1)
      }
    _ => ()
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
  let w = Writer::new()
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
  let w = Writer::new()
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
