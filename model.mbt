///|
/// Bit 4 of R's 16-bit gp/levels flag word (`S4_OBJECT_MASK` in Rinternals.h).
pub const S4_OBJECT_MASK : Int32 = 16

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
/// One cell in an R pairlist (`LISTSXP`) or `...` list (`DOTSXP`).
#derive(Debug, Eq)
pub(all) struct PairItem {
  tag : Value
  car : Value
  attrs : Array[(String, Value)]
  object : Bool
  levels : Int32
}

///|
/// Lossless representation of language/pairlist cells inside R bytecode
/// constant pools, including `BCREPDEF`/`BCREPREF` sharing and
/// `ATTRLANGSXP`/`ATTRLISTSXP` source-reference attributes.
#derive(Debug, Eq)
pub(all) enum BcLang {
  BcValue(Value)
  BcRepRef(Int32)
  BcRepDef(Int32, BcLang)
  BcNode(Bool, Array[(String, Value)], Value, BcLang, BcLang)
}

///|
#derive(Debug, Eq)
pub(all) enum BcConst {
  BcItem(Int32, Value)
  BcCode(BcBody)
  BcLang(BcLang)
}

///|
#derive(Debug, Eq)
pub(all) struct BcBody {
  code : Value
  consts : Array[BcConst]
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
  S4
  Expression(Array[Value])
  Pairlist(Array[PairItem], Value)
  Dots(Array[PairItem], Value)
  Closure(Value, Value, Value)
  Promise(Value, Value, Value)
  UserEnv(Int32, Bool, Value, Value, Value)
  EnvRef(Int32)
  Special(String)
  Builtin(String)
  Bytecode(Int32, BcBody)
  ExternalPtr(Int32, Value, Value)
  ExternalPtrRef(Int32)
  WeakRef(Int32)
  WeakRefRef(Int32)
  MissingArg
  UnboundValue
  Altrep(Value, Value)
}

///|
/// Attribute order and duplicate vector names are significant. A symbol
/// reference in an attribute name is resolved by the reader. `levels` stores
/// R's 16-bit `gp` flag word, including `S4_OBJECT_MASK` (0x10).
#derive(Debug, Eq)
pub(all) struct Value {
  data : Data
  attrs : Array[(String, Value)]
  object : Bool
  levels : Int32
}

///|
pub fn value(
  data : Data,
  attrs~ : Array[(String, Value)] = [],
  object~ : Bool = false,
  levels~ : Int32 = 0,
) -> Value {
  { data, attrs, object, levels, }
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
    Null
    | Symbol(_)
    | Environment(_)
    | S4
    | Closure(_, _, _)
    | Promise(_, _, _)
    | UserEnv(_, _, _, _, _)
    | EnvRef(_)
    | Special(_)
    | Builtin(_)
    | Bytecode(_, _)
    | ExternalPtr(_, _, _)
    | ExternalPtrRef(_)
    | WeakRef(_)
    | WeakRefRef(_)
    | MissingArg
    | UnboundValue
    | Altrep(_, _) => 0
    Call(_, args) => args.length() + 1
    Pairlist(items, _) | Dots(items, _) => items.length()
    Logicals(a) => a.length()
    Integers(a) => a.length()
    Doubles(a) => a.length()
    Complex(a) => a.length()
    Strings(a) => a.length()
    Raw(a) => a.length()
    List(a) | Expression(a) => a.length()
  }
}
