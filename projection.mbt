///|
/// An index holds the uncompressed stream once. Bare fixed-width columns
/// have no symbol dependencies and may be decoded independently later.
priv enum Column {
  Cached(Value)
  Span(Int32, Int32, Int32)
}

///|
pub struct FrameIndex {
  priv data : Bytes
  priv slots : Array[Column]
  priv attrs : Array[(String, Value)]
  priv object : Bool
  priv levels : Int32
  rows : Int32
  names : Array[String]
  deferred_bytes : Int32
}

///|
fn Data::is_vector(self : Data) -> Bool {
  match self {
    Logicals(_)
    | Integers(_)
    | Doubles(_)
    | Complex(_)
    | Strings(_)
    | Raw(_)
    | List(_)
    | Expression(_) => true
    _ => false
  }
}

///|
fn Reader::scan(self : Reader) -> (Column, Int32) raise RError {
  let start = self.pos
  let kind = self.word()
  let width = match kind {
    13 => 4
    14 => 8
    15 => 16
    24 => 1
    _ => 0
  }
  if width == 0 {
    // The object may introduce references used in later attributes.
    self.pos = start
    return (Cached(self.item(1)), 0)
  }
  guard self.nodes > 0 else { raise Limit(start, "object count") }
  self.nodes -= 1
  let n = self.read_length(width)
  let span = n * width
  let offset = self.pos
  ignore(self.take(span))
  (Span(kind, n, offset), span)
}

///|
/// Index an RDS frame without allocating the cells of plain integer, real,
/// complex or raw columns. Variable-width and attributed columns are read
/// once so that later symbol references remain valid.
pub fn index_frame(
  input : Bytes,
  max~ : Limits = limits(),
) -> FrameIndex raise RError {
  let (r, h) = Reader::begin(input, max)
  guard !h.workspace else { raise Invalid("expected RDS") }
  let flags = r.node(0)
  guard is_valid_flags(flags) &&
    (flags & 255) == 19 &&
    (flags & 512) != 0 &&
    (flags & 1024) == 0 else {
    raise Invalid("expected attributed R list")
  }
  let n = r.read_length(4)
  let slots = []
  let mut deferred_bytes = 0
  for _ in 0..<n {
    let (slot, size) = r.scan()
    slots.push(slot)
    deferred_bytes += size
  }
  let attrs = r.bindings(1)
  guard r.pos == r.data.length() else { raise BadData(r.pos, "trailing bytes") }
  let object = (flags & 256) != 0
  let levels = unpack_levels(flags)
  let meta = value(List([]), attrs~, object~, levels~)
  guard meta.inherits("data.frame") &&
    meta.attr("names") is Some({ data: Strings(labels), .. }) &&
    labels.length() == n &&
    meta.attr("row.names") is Some(rn) else {
    raise Invalid("expected data.frame metadata")
  }
  let rows = row_count(rn)
  let names = []
  for i, x in labels {
    guard x is Some(name) else { raise Invalid("missing column name") }
    let count = match slots[i] {
      Cached(column) => column.nrows()
      Span(_, length, _) => length
    }
    guard rows == count else { raise Invalid("length mismatch in \{name}") }
    names.push(name)
  }
  { data: r.data, slots, rows, names, attrs, object, levels, deferred_bytes, }
}

///|
pub fn FrameIndex::column_at(
  self : FrameIndex,
  i : Int32,
) -> Value raise RError {
  guard i >= 0 && i < self.slots.length() else {
    raise Invalid("column out of range")
  }
  match self.slots[i] {
    Cached(v) => v
    Span(kind, n, pos) => {
      // The only possible kinds here have no child nodes or attributes.
      let reader : Reader = {
        data: self.data,
        pos,
        depth: 0,
        nodes: 0,
        elements: 0,
        refs: [],
        next_ref_obj: 1,
        encoding: "",
      }
      value(reader.body(kind, n, 1))
    }
  }
}

///|
pub fn FrameIndex::select(
  self : FrameIndex,
  names : Array[String],
) -> Value raise RError {
  let positions : Map[String, Int32] = Map([])
  for i, key in self.names {
    positions[key] = if positions.contains(key) { -1 } else { i }
  }
  let cache : Map[Int32, Value] = Map([])
  let out = []
  for key in names {
    guard positions.get(key) is Some(pos) && pos >= 0 else {
      raise Invalid("absent or ambiguous column \{key}")
    }
    let col = match cache.get(pos) {
      Some(v) => v
      None => {
        let v = self.column_at(pos)
        cache[pos] = v
        v
      }
    }
    out.push(col)
  }
  let selected = value(Strings(names.map(fn(x) { Some(x) })))
  let attrs = self.attrs.map(fn(p) {
    if p.0 == "names" {
      ("names", selected)
    } else {
      p
    }
  })
  let result = value(List(out), attrs~, object=self.object, levels=self.levels)
  ignore(result.as_frame())
  result
}
