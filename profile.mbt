///|
/// NA and NaN are counted separately. Extrema are defined over finite
/// numeric observations only. R Date and POSIXct use their storage units.
#derive(Debug, Eq)
pub struct Profile {
  missing : Int32
  nan : Int32
  infinite : Int32
  minimum : Double?
  maximum : Double?
  samples : Array[String]
}

///|
priv struct Stats {
  mut missing : Int32
  mut nan : Int32
  mut infinite : Int32
  mut minimum : Double?
  mut maximum : Double?
  samples : Array[String]
  limit : Int32
}

///|
fn Stats::observe(self : Stats, x : Double) -> Unit {
  if x.is_nan() {
    self.nan += 1
  } else if x.is_inf() {
    self.infinite += 1
  } else {
    if self.minimum is None || x < self.minimum.unwrap_or(x) {
      self.minimum = Some(x)
    }
    if self.maximum is None || x > self.maximum.unwrap_or(x) {
      self.maximum = Some(x)
    }
  }
}

///|
fn Stats::show(self : Stats, label : String) -> Unit {
  if self.samples.length() < self.limit {
    self.samples.push(label)
  }
}

///|
fn Stats::absent(self : Stats) -> Unit {
  self.missing += 1
  self.show("NA")
}

///|
fn Real::label(self : Real) -> String {
  match self {
    Missing => "NA"
    Number(n) =>
      if n.is_nan() {
        "NaN"
      } else if n.is_inf() {
        if n < 0.0 {
          "-Inf"
        } else {
          "Inf"
        }
      } else {
        n.to_string()
      }
  }
}

///|
/// Preview atomic values without treating the text "NA" as missing. List
/// elements are summarized by length, never recursively evaluated.
pub fn Value::profile(
  self : Value,
  preview~ : Int32 = 4,
) -> Profile raise RError {
  guard preview >= 0 && preview <= 100 else {
    raise Invalid("preview must be 0..100")
  }
  let stats : Stats = {
    missing: 0,
    nan: 0,
    infinite: 0,
    minimum: None,
    maximum: None,
    samples: [],
    limit: preview,
  }
  match self.data {
    Integers(a) => {
      let categories = if self.inherits("factor") {
        Some(self.as_factor().levels)
      } else {
        None
      }
      for x in a {
        match x {
          None => stats.absent()
          Some(i) =>
            match categories {
              Some(levels) => stats.show(levels[i - 1].unwrap_or("<NA level>"))
              None => {
                stats.observe(i.to_double())
                if stats.samples.length() < preview {
                  stats.show(i.to_string())
                }
              }
            }
        }
      }
    }
    Doubles(a) =>
      for x in a {
        match x {
          Missing => stats.absent()
          Number(n) => {
            stats.observe(n)
            if stats.samples.length() < preview {
              stats.show(x.label())
            }
          }
        }
      }
    Logicals(a) =>
      for x in a {
        match x {
          None => stats.absent()
          Some(b) => stats.show(if b { "TRUE" } else { "FALSE" })
        }
      }
    Strings(a) =>
      for x in a {
        match x {
          None => stats.absent()
          Some(s) =>
            if stats.samples.length() < preview {
              stats.show("\"" + s + "\"")
            }
        }
      }
    Complex(a) =>
      for (re, im) in a {
        match (re, im) {
          (Number(x), Number(y)) =>
            if x.is_nan() || y.is_nan() {
              stats.nan += 1
            } else if x.is_inf() || y.is_inf() {
              stats.infinite += 1
            }
          _ => stats.missing += 1
        }
        if stats.samples.length() < preview {
          stats.show("(" + re.label() + ", " + im.label() + ")")
        }
      }
    Raw(a) =>
      for i in 0..<preview.min(a.length()) {
        stats.show(a[i].to_hex())
      }
    List(a) | Expression(a) =>
      for i in 0..<preview.min(a.length()) {
        stats.show("[" + a[i].length().to_string() + "]")
      }
    S4 => {
      let slots = self.s4_slots()
      for i in 0..<preview.min(slots.length()) {
        stats.show("@" + slots[i].0)
      }
    }
    _ => ()
  }
  {
    missing: stats.missing,
    nan: stats.nan,
    infinite: stats.infinite,
    minimum: stats.minimum,
    maximum: stats.maximum,
    samples: stats.samples,
  }
}
