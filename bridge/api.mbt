///|
fn summary(v : @moonrds.Value) -> Json {
  let kind = match v.data {
    Null => "NULL"
    Symbol(_) => "symbol"
    Environment(_) => "environment marker"
    Call(_, _) => "language"
    Logicals(_) => "logical"
    Integers(_) => "integer"
    Doubles(_) => "double"
    Complex(_) => "complex"
    Strings(_) => "character"
    Raw(_) => "raw"
    List(_) => "list"
    S4 => "S4"
    Expression(_) => "expression"
    Pairlist(_, _) => "pairlist"
    Dots(_, _) => "..."
    Closure(_, _, _) => "closure"
    Promise(_, _, _) => "promise"
    UserEnv(_, _, _, _, _) => "environment"
    EnvRef(_) => "environment ref"
    Special(_) => "special"
    Builtin(_) => "builtin"
    Bytecode(_, _) => "bytecode"
    ExternalPtr(_, _, _) => "externalptr"
    ExternalPtrRef(_) => "externalptr ref"
    WeakRef(_) => "weakref"
    WeakRefRef(_) => "weakref ref"
    MissingArg => "missing"
    UnboundValue => "unbound"
    Altrep(_, _) => "altrep"
  }
  let cls = match v.attr("class") {
    Some({ data: Strings(xs), .. }) => xs
    _ => []
  }
  let is_s4 = v.is_s4()
  let slots : Array[String] = if is_s4 {
    v.s4_slots().map(fn(p) { p.0 })
  } else {
    []
  }
  {
    "storage": @json.to_json(kind),
    "length": @json.to_json(v.length()),
    "s4": @json.to_json(is_s4),
    "slots": @json.to_json(slots),
    "class": @json.to_json(
      cls.map(fn(x) {
        match x {
          Some(s) => Json::string(s)
          None => Json::null()
        }
      }),
    ),
  }
}

///|
fn details(col : @moonrds.Value) -> Json raise {
  let stats = col.profile()
  let lo = match stats.minimum {
    Some(x) => Json::number(x)
    None => Json::null()
  }
  let hi = match stats.maximum {
    Some(x) => Json::number(x)
    None => Json::null()
  }
  {
    "na": @json.to_json(stats.missing),
    "nan": @json.to_json(stats.nan),
    "infinite": @json.to_json(stats.infinite),
    "min": lo,
    "max": hi,
    "samples": @json.to_json(stats.samples),
  }
}

///|
fn apply(
  input : Bytes,
  op : String,
  args : String,
  version : Int32,
  compressed : Bool,
) -> Bytes raise {
  if op == "select" {
    let names : Array[String] = @json.from_json(@json.parse(args[:]))
    return @moonrds.write(
      @moonrds.index_frame(input).select(names),
      version~,
      gzip=compressed,
    )
  }
  let (h, doc) = @moonrds.decode(input)
  if doc is Workspace(entries) {
    match op {
      "rewrite" => @moonrds.save(entries, version~, gzip=compressed)
      "extract" => {
        let matches = entries.filter(fn(p) { p.0 == args })
        guard matches.length() == 1 else { fail("expected a unique binding") }
        @moonrds.write(matches[0].1, version~, gzip=compressed)
      }
      "inspect" => {
        let fields : Array[Json] = entries.map(fn(p) {
          { "name": @json.to_json(p.0), "value": summary(p.1) }
        })
        let out : Json = {
          "workspace": true,
          "gzip": @json.to_json(h.compressed),
          "version": @json.to_json(h.version),
          "objects": @json.to_json(fields),
        }
        @utf8.encode(out.stringify()[:])
      }
      _ => fail("expected inspect, rewrite or extract for RData")
    }
  } else {
    guard doc is Single(v) else { fail("expected RDS") }
    match op {
      "rewrite" => @moonrds.write(v, version~, gzip=compressed)
      "positions" => {
        let indices : Array[Int32] = @json.from_json(@json.parse(args[:]))
        @moonrds.write(v.as_frame().project(indices), version~, gzip=compressed)
      }
      "eager" => {
        let names : Array[String] = @json.from_json(@json.parse(args[:]))
        @moonrds.write(v.as_frame().select(names), version~, gzip=compressed)
      }
      "inspect" => {
        let mut cols : Array[Json] = []
        let mut rows : Int32? = None
        if v.inherits("data.frame") {
          let f = v.as_frame()
          rows = Some(f.rows)
          cols = [
            for i, col in f.columns => {
              let item : Json = {
                "name": @json.to_json(f.names[i]),
                "value": summary(col),
                "profile": details(col),
              }
              item
            }
          ]
        }
        let out : Json = {
          "workspace": false,
          "version": @json.to_json(h.version),
          "gzip": @json.to_json(h.compressed),
          "object": summary(v),
          "profile": details(v),
          "rows": match rows {
            Some(n) => Json::number(n.to_double())
            None => Json::null()
          },
          "columns": @json.to_json(cols),
        }
        @utf8.encode(out.stringify()[:])
      }
      _ => fail("expected inspect, rewrite or select for RDS")
    }
  }
}

///|
/// Bytes are passed as Uint8Array. A zero status byte precedes success;
/// errors have status 1 and a UTF-8 diagnostic, never a partial document.
#export_name("process_r")
pub fn process_r(
  input : Bytes,
  op : String,
  args : String,
  version : Int32,
  compressed : Bool,
) -> Bytes {
  let b = @buffer.Buffer()
  let out = apply(input, op, args, version, compressed) catch {
    e => {
      b.write_byte(1)
      b.write_string_utf8(@debug.to_string(e)[:])
      return b.to_bytes()
    }
  }
  b.write_byte(0)
  b.write_bytesview(out[:])
  b.to_bytes()
}

///|
/// Data built entirely in MoonBit for use in an independent R session.
#export_name("example")
pub fn example() -> Bytes {
  fn make_sample() -> Bytes raise {
    let frame = @moonrds.data_frame([
      ("id", @moonrds.value(Integers([Some(7), None, Some(9)]))),
      (
        "site",
        @moonrds.factor(
          [Some(2), None, Some(1)],
          [Some("北"), Some("南")],
          ordered=true,
        ),
      ),
      ("day", @moonrds.dates([Number(-1.0), Missing, Number(2.0)])),
      ("time", @moonrds.timestamps([Number(0.125), Missing, Number(100.0)])),
      (
        "reading",
        @moonrds.value(Doubles([Number(1.25), Missing, Number(0.0 / 0.0)])),
      ),
    ])
    @moonrds.write(frame)
  }
  make_sample() catch {
    _ => b""
  }
}

///|
/// S4 objects built entirely in MoonBit (pure S4SXP + S4 extending numeric)
/// for verification in an independent R session.
#export_name("example_s4")
pub fn example_s4() -> Bytes {
  fn make_s4_sample() -> Bytes raise {
    let pure = @moonrds.s4_object(
      "MoonSample",
      [
        ("id", @moonrds.value(Integers([Some(1), Some(2), None]))),
        ("label", @moonrds.value(Strings([Some("alpha"), Some("β")]))),
      ],
      package_name=Some(".GlobalEnv"),
    )
    let measured = @moonrds.s4_value(
      Doubles([Number(12.5), Missing, Number(18.0)]),
      "MoonMeasured",
      [("unit", @moonrds.value(Strings([Some("degC")])))],
      package_name=Some(".GlobalEnv"),
    )
    @moonrds.write(@moonrds.value(List([pure, measured])))
  }
  make_s4_sample() catch {
    _ => b""
  }
}

///|
/// Fixed input for the JS benchmark. The last column is selected so
/// both paths must traverse the whole stream and trailing metadata.
#export_name("benchmark_data")
pub fn benchmark_data() -> Bytes {
  fn build() -> Bytes raise {
    let fields = [
      for j in 0..<8 => {
        let a = @moonrds.value(
          Doubles(
            Array::makei(50000, fn(i) { Number((i * 8 + j).to_double() / 8.0) }),
          ),
        )
        ("c" + j.to_string(), a)
      }
    ]
    @moonrds.write(@moonrds.data_frame(fields), gzip=false)
  }
  build() catch {
    _ => b""
  }
}
