///|
/// Byte positions are relative to the uncompressed stream.
#derive(Debug)
pub suberror RError {
  BadData(Int32, String)
  Unsupported(Int32, String)
  Limit(Int32, String)
  Invalid(String)
}

///|
/// Resource budgets apply to a whole document, including nested attributes.
#derive(Debug)
pub(all) struct Limits {
  bytes : Int32
  elements : Int32
  depth : Int32
  nodes : Int32
}

///|
pub fn limits() -> Limits {
  { bytes: 67108864, elements: 4000000, depth: 96, nodes: 1000000, }
}

///|
#derive(Debug, Eq)
pub(all) struct Header {
  workspace : Bool
  compressed : Bool
  version : Int32
  writer : Int32
  minimum : Int32
  encoding : String
}

///|
/// Entries tracked in R's document-wide 1-based `REFSXP` reference table.
priv enum RefTarget {
  RefSymbol(String)
  RefEnv(Int32)
  RefExtPtr(Int32)
  RefWeakRef(Int32)
  RefPackage(Array[String?])
  RefNamespace(Array[String?])
  RefPersist(Array[String?])
}

///|
priv struct Reader {
  data : Bytes
  mut pos : Int32
  mut encoding : String
  mut elements : Int32
  mut nodes : Int32
  refs : Array[RefTarget]
  mut next_ref_obj : Int32
  depth : Int32
}

///|
fn is_valid_flags(flags : Int32) -> Bool {
  (flags.reinterpret_as_uint() & 0xF0000800U) == 0U
}

///|
fn unpack_levels(flags : Int32) -> Int32 {
  ((flags.reinterpret_as_uint() >> 12) & 0xFFFFU).reinterpret_as_int()
}

///|
fn pack_flags(
  kind : Int32,
  levels : Int32,
  object : Bool,
  has_attr : Bool,
  has_tag : Bool,
) -> Int32 raise RError {
  guard levels >= 0 && levels <= 0xFFFF else {
    raise Invalid("levels must be 0..65535")
  }
  let u = (kind & 255).reinterpret_as_uint() |
    (levels.reinterpret_as_uint() << 12) |
    (if object { 256U } else { 0U }) |
    (if has_attr { 512U } else { 0U }) |
    (if has_tag { 1024U } else { 0U })
  u.reinterpret_as_int()
}

///|
fn Reader::take(self : Reader, n : Int32) -> BytesView raise RError {
  guard n >= 0 && n <= self.data.length() - self.pos else {
    raise BadData(self.pos, "truncated data")
  }
  let i = self.pos
  self.pos += n
  self.data[i:self.pos]
}

///|
fn Reader::word(self : Reader) -> Int32 raise RError {
  let v = self.take(4)
  (v[0].to_int() << 24) |
  (v[1].to_int() << 16) |
  (v[2].to_int() << 8) |
  v[3].to_int()
}

///|
fn Reader::begin(input : Bytes, max : Limits) -> (Reader, Header) raise RError {
  guard max.bytes > 0 &&
    max.elements >= 0 &&
    max.nodes > 0 &&
    max.depth >= 1 &&
    max.depth <= 256 else {
    raise Invalid("invalid resource limits (depth must be 1..256)")
  }
  guard input.length() <= max.bytes else { raise Limit(0, "input bytes") }
  let compressed = input.length() >= 2 && input[0] == 0x1f && input[1] == 0x8b
  let data = if compressed {
    @gzip.decompress(input[:], max_output_bytes=max.bytes) catch {
      @gzip.GzipError(@gzip.OutputLimitExceeded(..), _) =>
        raise Limit(0, "decompressed bytes")
      _ => raise BadData(0, "invalid gzip stream")
    }
  } else {
    input
  }
  let r : Reader = {
    data,
    pos: 0,
    depth: max.depth,
    elements: max.elements,
    nodes: max.nodes,
    refs: [],
    next_ref_obj: 1,
    encoding: "",
  }
  let workspace = data.length() > 0 && data[0] == b'R'
  let outer = if workspace {
    match r.take(5).to_owned() {
      b"RDX2\n" => 2
      b"RDX3\n" => 3
      _ => raise Unsupported(0, "expected RDX2 or RDX3 workspace")
    }
  } else {
    0
  }
  guard r.take(2).to_owned() == b"X\n" else {
    raise Unsupported(0, "expected XDR format (raw or gzip)")
  }
  let version = r.word()
  guard version == 2 || version == 3 else {
    raise Unsupported(r.pos - 4, "serialization version")
  }
  guard outer == 0 || version == outer else {
    raise BadData(r.pos - 4, "mismatched workspace header")
  }
  let writer = r.word()
  let minimum = r.word()
  if version == 3 {
    let n = r.word()
    guard n > 0 && n <= 256 else { raise BadData(r.pos - 4, "encoding length") }
    r.encoding = @utf8.decode(r.take(n)) catch {
      _ => raise BadData(r.pos - n, "encoding")
    }
  }
  (
    r,
    { workspace, compressed, version, writer, minimum, encoding: r.encoding, },
  )
}

///|
/// Inspect only the framing. This does not validate the object body.
pub fn header(input : Bytes, max~ : Limits = limits()) -> Header raise RError {
  Reader::begin(input, max).1
}
