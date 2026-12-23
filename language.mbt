///|
/// Markers for singleton environments. No attached bindings or R evaluation.
#derive(Debug, Eq)
pub(all) enum EnvMarker {
  Global
  Base
  Empty
  BaseNamespace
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
  value(Call(head, args), attrs~, object=(flags & 256) != 0)
}
