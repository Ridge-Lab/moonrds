///|
/// Typed metadata for a categorical vector. Codes use R's one-based convention.
#derive(Debug, Eq)
pub struct Factor {
  levels : Array[String?]
  codes : Array[Int32?]
  ordered : Bool
}

///|
pub fn Value::inherits(self : Value, name : String) -> Bool {
  match self.attr("class") {
    Some({ data: Strings(a), .. }) => a.contains(Some(name))
    _ => false
  }
}

///|
fn Factor::check(self : Factor) -> Unit raise RError {
  let seen : Map[String, Bool] = Map([])
  let mut na = false
  for level in self.levels {
    match level {
      None => {
        if na {
          raise Invalid("duplicate missing level")
        }
        na = true
      }
      Some(label) => {
        if seen.contains(label) {
          raise Invalid("duplicate factor level")
        }
        seen[label] = true
      }
    }
  }
  for code in self.codes {
    if code is Some(i) && (i < 1 || i > self.levels.length()) {
      raise Invalid("factor code outside levels")
    }
  }
}

///|
/// Retain unused levels and distinguish missing codes from an NA level.
pub fn factor(
  codes : Array[Int32?],
  levels : Array[String?],
  ordered~ : Bool = false,
) -> Value raise RError {
  let f : Factor = { codes, levels, ordered, }
  f.check()
  let cls = if ordered {
    [Some("ordered"), Some("factor")]
  } else {
    [Some("factor")]
  }
  value(Integers(codes), object=true, attrs=[
    ("levels", value(Strings(levels))),
    ("class", value(Strings(cls))),
  ])
}

///|
pub fn Value::as_factor(self : Value) -> Factor raise RError {
  guard self.inherits("factor") &&
    self.data is Integers(codes) &&
    self.attr("levels") is Some({ data: Strings(levels), .. }) else {
    raise Invalid("expected factor with integer codes and string levels")
  }
  let f : Factor = { codes, levels, ordered: self.inherits("ordered"), }
  f.check()
  f
}

///|
/// Resolve codes for display, preserving missing values.
pub fn Factor::labels(self : Factor) -> Array[String?] raise RError {
  self.check()
  self.codes.map(fn(code) {
    match code {
      None => None
      Some(i) => self.levels[i - 1]
    }
  })
}

///|
/// Days since the Unix epoch, as used by base R's Date class.
pub fn dates(days : Array[Real]) -> Value {
  value(Doubles(days), object=true, attrs=[
    ("class", value(Strings([Some("Date")]))),
  ])
}

///|
/// Seconds since the Unix epoch. No timezone conversion is performed.
pub fn timestamps(seconds : Array[Real], zone~ : String = "UTC") -> Value {
  value(Doubles(seconds), object=true, attrs=[
    ("class", value(Strings([Some("POSIXct"), Some("POSIXt")]))),
    ("tzone", value(Strings([Some(zone)]))),
  ])
}
