///|
/// Markers for singleton, package, namespace and persistent environments.
/// MoonRDS preserves them as data and never executes R code or loads packages.
#derive(Debug, Eq)
pub(all) enum EnvMarker {
  Global
  Base
  Empty
  BaseNamespace
  Package(Array[String?])
  Namespace(Array[String?])
  Persist(Array[String?])
}

///|
/// Construct an ordinary tagged or untagged R pairlist (`LISTSXP`).
pub fn pairlist(entries : Array[(String?, Value)]) -> Value {
  if entries.is_empty() {
    return value(Null)
  }
  let items : Array[PairItem] = entries.map(fn(entry) {
    let tag = match entry.0 {
      Some(name) => value(Symbol(name))
      None => value(Null)
    }
    { tag, car: entry.1, attrs: [], object: false, levels: 0, }
  })
  value(Pairlist(items, value(Null)))
}

///|
/// Calls carry their attributes before the CAR, unlike vectors. Preserve
/// the expression tree as data; never invoke a function named by the file.
fn Reader::call_body(
  self : Reader,
  flags : Int32,
  depth : Int32,
) -> Value raise RError {
  guard (flags & 1024) == 0 else {
    raise Unsupported(self.pos, "tagged call head")
  }
  let attrs = if (flags & 512) != 0 { self.bindings(depth) } else { [] }
  let head = self.item(depth)
  let args = []
  while true {
    let code = self.node(depth)
    if code == 254 {
      break
    }
    let tag = match code {
      2 => None
      1026 => Some(self.symbol(depth + 1))
      _ => raise Unsupported(self.pos - 4, "call pairlist")
    }
    args.push((tag, self.item(depth + 1)))
  }
  value(
    Call(head, args),
    attrs~,
    object=(flags & 256) != 0,
    levels=unpack_levels(flags),
  )
}

///|
/// Walk `LISTSXP` (2) and `DOTSXP` (17) spines iteratively to avoid call-stack
/// growth on long pairlists (such as environment frames or formals).
fn Reader::pair_body(
  self : Reader,
  flags : Int32,
  is_dots : Bool,
  depth : Int32,
) -> Value raise RError {
  let root_object = (flags & 256) != 0
  let root_levels = unpack_levels(flags)
  let root_attrs = if (flags & 512) != 0 { self.bindings(depth) } else { [] }
  let first_tag = if (flags & 1024) != 0 {
    self.item(depth)
  } else {
    value(Null)
  }
  let first_car = self.item(depth)
  let items : Array[PairItem] = [
    { tag: first_tag, car: first_car, attrs: [], object: false, levels: 0, },
  ]
  let mut cdr = value(Null)
  while true {
    let next_flags = self.node(depth)
    if next_flags == 254 {
      cdr = value(Null)
      break
    }
    let next_kind = next_flags & 255
    if is_valid_flags(next_flags) &&
      (next_kind == 2 || (is_dots && next_kind == 17)) {
      let node_attrs = if (next_flags & 512) != 0 {
        self.bindings(depth + 1)
      } else {
        []
      }
      let node_tag = if (next_flags & 1024) != 0 {
        self.item(depth + 1)
      } else {
        value(Null)
      }
      let node_car = self.item(depth + 1)
      items.push({
        tag: node_tag,
        car: node_car,
        attrs: node_attrs,
        object: (next_flags & 256) != 0,
        levels: unpack_levels(next_flags),
      })
    } else {
      cdr = self.item_with_flags(next_flags, depth)
      break
    }
  }
  if is_dots {
    guard cdr.data is Null else {
      raise BadData(self.pos, "invalid '...' list")
    }
    value(
      Dots(items, cdr),
      attrs=root_attrs,
      object=root_object,
      levels=root_levels,
    )
  } else {
    value(
      Pairlist(items, cdr),
      attrs=root_attrs,
      object=root_object,
      levels=root_levels,
    )
  }
}

///|
/// Read an R bytecode constant pool language/pairlist node (`ReadBCLang`).
fn Reader::read_bc_lang(
  self : Reader,
  kind : Int32,
  reps_len : Int32,
  depth : Int32,
) -> BcLang raise RError {
  guard depth <= self.depth else { raise Limit(self.pos, "nesting depth") }
  guard self.nodes > 0 else { raise Limit(self.pos, "object count") }
  self.nodes -= 1
  match kind {
    243 => {
      let idx = self.word()
      guard idx >= 0 && idx < reps_len else {
        raise BadData(self.pos - 4, "invalid BCREPREF index")
      }
      BcRepRef(idx)
    }
    244 => {
      let pos = self.word()
      guard pos >= 0 && pos < reps_len else {
        raise BadData(self.pos - 4, "invalid BCREPDEF index")
      }
      let inner = self.word()
      guard inner == 2 || inner == 6 || inner == 239 || inner == 240 else {
        raise BadData(self.pos - 4, "invalid BCREPDEF inner type")
      }
      BcRepDef(pos, self.read_bc_lang(inner, reps_len, depth + 1))
    }
    2 | 6 | 239 | 240 => {
      let is_lang = kind == 6 || kind == 240
      let has_attr = kind == 239 || kind == 240
      let attrs = if has_attr { self.bindings(depth + 1) } else { [] }
      let tag = self.item(depth + 1)
      let car_kind = self.word()
      let car = self.read_bc_lang(car_kind, reps_len, depth + 1)
      let cdr_kind = self.word()
      let cdr = self.read_bc_lang(cdr_kind, reps_len, depth + 1)
      BcNode(is_lang, attrs, tag, car, cdr)
    }
    _ => BcValue(self.item(depth + 1))
  }
}

///|
/// Read a single bytecode body (`ReadBC1`).
fn Reader::read_bc1(
  self : Reader,
  reps_len : Int32,
  depth : Int32,
) -> BcBody raise RError {
  guard depth <= self.depth else { raise Limit(self.pos, "nesting depth") }
  let code = self.item(depth + 1)
  let n = self.count(self.word(), 4)
  let consts : Array[BcConst] = []
  for _ in 0..<n {
    let ctype = self.word()
    let entry : BcConst = match ctype {
      21 => BcCode(self.read_bc1(reps_len, depth + 1))
      2 | 6 | 239 | 240 | 243 | 244 =>
        BcLang(self.read_bc_lang(ctype, reps_len, depth + 1))
      _ => BcItem(ctype, self.item(depth + 1))
    }
    consts.push(entry)
  }
  { code, consts, }
}

///|
/// Read a top-level `BCODESXP` payload (`ReadBC`).
fn Reader::read_bc(
  self : Reader,
  depth : Int32,
) -> (Int32, BcBody) raise RError {
  let reps_len = self.word()
  guard reps_len >= 0 && reps_len <= self.nodes else {
    raise Limit(self.pos - 4, "bytecode repetition table size")
  }
  let body = self.read_bc1(reps_len, depth)
  (reps_len, body)
}
