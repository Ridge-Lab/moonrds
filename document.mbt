///|
#derive(Debug, Eq)
pub(all) enum Document {
  Single(Value)
  Workspace(Array[(String, Value)])
}

///|
/// Decode an unknown envelope in one pass, including gzip inflation.
pub fn decode(
  input : Bytes,
  max~ : Limits = limits(),
) -> (Header, Document) raise RError {
  let (r, h) = Reader::begin(input, max)
  let doc : Document = if h.workspace {
    Workspace(r.bindings(0))
  } else {
    Single(r.item(0))
  }
  guard r.pos == r.data.length() else {
    raise BadData(r.pos, "trailing document bytes")
  }
  (h, doc)
}
