///|
/// The R NA payload must be recognized before a backend converts bits to
/// a floating point value. In particular, a JS Number can quiet an sNaN.
#derive(Debug, Eq)
pub(all) enum Real {
  Missing
  Number(Double)
}

///|
fn real_bits(bits : UInt64) -> Real {
  if (bits & 0x7ff00000ffffffffUL) == 0x7ff00000000007a2UL {
    Missing
  } else {
    Number(bits.reinterpret_as_double())
  }
}

///|
#derive(Debug, Eq)
pub(all) enum Data {
  Null
  Symbol(String)
  Environment(EnvMarker)
  Call(Value, Array[(String?, Value)])
  Logicals(Array[Bool?])
  Integers(Array[Int32?])
  Doubles(Array[Real])
  Complex(Array[(Real, Real)])
  Strings(Array[String?])
  Raw(Bytes)
  List(Array[Value])
}

///|
/// Attribute order and duplicate vector names are significant. A symbol
/// reference in an attribute name is resolved by the reader.
#derive(Debug, Eq)
pub(all) struct Value {
  data : Data
  attrs : Array[(String, Value)]
  object : Bool
}

///|
pub fn value(
  data : Data,
  attrs~ : Array[(String, Value)] = [],
  object~ : Bool = false,
) -> Value {
  { data, attrs, object, }
}

///|
pub fn Value::attr(self : Value, key : String) -> Value? {
  for (name, v) in self.attrs {
    if name == key {
      return Some(v)
    }
  }
  None
}

///|
pub fn Value::length(self : Value) -> Int32 {
  match self.data {
    Null | Symbol(_) | Environment(_) => 0
    Call(_, args) => args.length() + 1
    Logicals(a) => a.length()
    Integers(a) => a.length()
    Doubles(a) => a.length()
    Complex(a) => a.length()
    Strings(a) => a.length()
    Raw(a) => a.length()
    List(a) => a.length()
  }
}
