///|
/// Validated view of an R data.frame. Duplicate names are kept in order.
#derive(Debug, Eq)
pub struct Frame {
  rows : Int32
  names : Array[String]
  columns : Array[Value]
  row_names : Value
  source : Value
}

///|
fn row_count(v : Value) -> Int32 raise RError {
  match v.data {
    Integers([None, Some(n)]) => {
      guard n != -2147483648 else { raise Invalid("invalid row count") }
      if n < 0 {
        -n
      } else {
        n
      }
    }
    Integers(xs) => {
      let seen : Map[Int32, Bool] = Map([])
      for x in xs {
        guard x is Some(i) && !seen.contains(i) else {
          raise Invalid("missing or duplicate row identifier")
        }
        seen[i] = true
      }
      xs.length()
    }
    Strings(xs) => {
      let seen : Map[String, Bool] = Map([])
      for x in xs {
        guard x is Some(s) && !seen.contains(s) else {
          raise Invalid("missing or duplicate row name")
        }
        seen[s] = true
      }
      xs.length()
    }
    _ => raise Invalid("row.names must be integer or character")
  }
}

///|
fn Value::nrows(self : Value) -> Int32 raise RError {
  guard self.data.is_vector() else { raise Invalid("expected a vector column") }
  if self.inherits("factor") {
    ignore(self.as_factor())
  }
  if self.inherits("data.frame") {
    guard self.attr("row.names") is Some(rn) else {
      raise Invalid("missing nested row names")
    }
    row_count(rn)
  } else if self.attr("dim") is Some(_) {
    self.shape()[0]
  } else {
    self.length()
  }
}

///|
pub fn Value::as_frame(self : Value) -> Frame raise RError {
  guard self.inherits("data.frame") &&
    self.data is List(columns) &&
    self.attr("names") is Some({ data: Strings(labels), .. }) &&
    labels.length() == columns.length() &&
    self.attr("row.names") is Some(row_names) else {
    raise Invalid("expected data.frame with names and row.names")
  }
  let names = []
  let rows = row_count(row_names)
  for i, x in labels {
    guard x is Some(name) else { raise Invalid("missing column name") }
    guard columns[i].nrows() == rows else {
      raise Invalid("length mismatch in column \{name}")
    }
    names.push(name)
  }
  { rows, names, columns, row_names, source: self, }
}

///|
fn compact_rows(rows : Int32) -> Value {
  value(Integers(if rows == 0 { [] } else { [None, Some(-rows)] }))
}

///|
/// Infer row count from the first column. Pass row_names to construct a
/// frame with explicit labels or a nonzero number of rows and no columns.
pub fn data_frame(
  columns : Array[(String, Value)],
  row_names? : Value,
) -> Value raise RError {
  let names = columns.map(fn(p) { Some(p.0) })
  let rn = match row_names {
    Some(x) => x
    None =>
      compact_rows(if columns.is_empty() { 0 } else { columns[0].1.nrows() })
  }
  let result = value(List(columns.map(fn(p) { p.1 })), object=true, attrs=[
    ("names", value(Strings(names))),
    ("class", value(Strings([Some("data.frame")]))),
    ("row.names", rn),
  ])
  ignore(result.as_frame())
  result
}

///|
pub fn Frame::index(self : Frame, name : String) -> Int32 raise RError {
  let mut found = -1
  for i, label in self.names {
    if name == label {
      guard found < 0 else {
        raise Invalid("ambiguous column \{name}, use positions")
      }
      found = i
    }
  }
  guard found >= 0 else { raise Invalid("missing column \{name}") }
  found
}

///|
pub fn Frame::column(self : Frame, name : String) -> Value raise RError {
  let i = self.index(name)
  guard i < self.columns.length() else { raise Invalid("modified frame") }
  self.columns[i]
}

///|
/// Project by position, including a zero-column result, preserving row names
/// and the original class. Unknown subclass metadata is passed through.
pub fn Frame::project(
  self : Frame,
  indices : Array[Int32],
) -> Value raise RError {
  let names = []
  let columns = []
  for i in indices {
    guard i >= 0 && i < self.names.length() && i < self.columns.length() else {
      raise Invalid("column index out of bounds")
    }
    names.push(Some(self.names[i]))
    columns.push(self.columns[i])
  }
  let attrs = self.source.attrs.map(fn(p) {
    if p.0 == "names" {
      ("names", value(Strings(names)))
    } else {
      p
    }
  })
  let result = { ..self.source, data: List(columns), attrs, }
  ignore(result.as_frame())
  result
}

///|
pub fn Frame::select(self : Frame, names : Array[String]) -> Value raise RError {
  self.project([ for name in names => self.index(name) ])
}
