///|
test "expressions, pairlists, dots, primitives and promises roundtrip" {
  let call_expr = @moonrds.value(
    Call(@moonrds.value(Symbol("+")), [
      (None, @moonrds.value(Symbol("x"))),
      (None, @moonrds.value(Doubles([Number(1.0)]))),
    ]),
  )
  let expr_vec = @moonrds.value(
    Expression([call_expr, @moonrds.value(Symbol("y"))]),
  )
  let plist = @moonrds.pairlist([
    (Some("a"), @moonrds.value(Integers([Some(1)]))),
    (None, @moonrds.value(Strings([Some("two")]))),
  ])
  let improper_plist = @moonrds.value(
    Pairlist(
      [
        {
          tag: @moonrds.value(Symbol("head")),
          car: @moonrds.value(Integers([Some(10)])),
          attrs: [],
          object: false,
          levels: 0,
        },
      ],
      @moonrds.value(Integers([Some(20)])),
    ),
  )
  let dots = @moonrds.value(
    Dots(
      [
        {
          tag: @moonrds.value(Symbol("k")),
          car: @moonrds.value(Doubles([Number(3.5)])),
          attrs: [],
          object: false,
          levels: 0,
        },
      ],
      @moonrds.value(Null),
    ),
  )
  let prom = @moonrds.value(
    Promise(
      @moonrds.value(Environment(Base)),
      @moonrds.value(UnboundValue),
      call_expr,
    ),
  )
  let bundle = @moonrds.value(
    List([
      expr_vec,
      plist,
      improper_plist,
      dots,
      prom,
      @moonrds.value(Special("if")),
      @moonrds.value(Builtin("sum")),
      @moonrds.value(MissingArg),
      @moonrds.value(UnboundValue),
    ]),
  )
  for version in [2, 3] {
    for gzip in [true, false] {
      assert_true(
        @moonrds.read(@moonrds.write(bundle, version~, gzip~)) == bundle,
      )
    }
  }
}

///|
test "closures and BCODESXP bytecode with BCREPDEF/BCREPREF and ATTRLANGSXP" {
  let shared_call : @moonrds.BcLang = BcRepDef(
    0,
    BcNode(
      true,
      [("srcref", @moonrds.value(Integers([Some(1), Some(2)])))],
      @moonrds.value(Null),
      BcValue(@moonrds.value(Symbol("+"))),
      BcNode(
        false,
        [],
        @moonrds.value(Null),
        BcValue(@moonrds.value(Symbol("x"))),
        BcNode(
          false,
          [],
          @moonrds.value(Null),
          BcValue(@moonrds.value(Doubles([Number(2.0)]))),
          BcValue(@moonrds.value(Null)),
        ),
      ),
    ),
  )
  let inner_bc : @moonrds.BcBody = {
    code: @moonrds.value(Integers([Some(12), Some(0)])),
    consts: [BcItem(14, @moonrds.value(Doubles([Number(42.0)])))],
  }
  let bc = @moonrds.value(
    Bytecode(2, {
      code: @moonrds.value(Integers([Some(12), Some(1), Some(2)])),
      consts: [
        BcLang(shared_call),
        BcLang(BcRepRef(0)),
        BcCode(inner_bc),
        BcItem(16, @moonrds.value(Strings([Some("const")]))),
      ],
    }),
  )
  let formals = @moonrds.pairlist([
    (Some("x"), @moonrds.value(MissingArg)),
    (Some("y"), @moonrds.value(Doubles([Number(2.0)]))),
  ])
  let closure = @moonrds.value(
    Closure(@moonrds.value(Environment(Base)), formals, bc),
    levels=32,
  )
  for version in [2, 3] {
    let rt = @moonrds.read(@moonrds.write(closure, version~))
    assert_true(rt == closure)
  }
}

///|
test "user environments, shared REFSXP, cycles, S4 env, extptr, weakref and namespaces" {
  // User environment containing a self-reference via EnvRef(1) and shared twice in a list.
  let frame = @moonrds.pairlist([
    (Some("x"), @moonrds.value(Integers([Some(7)]))),
    (Some("self"), @moonrds.value(EnvRef(1))),
  ])
  let env1 = @moonrds.value(
    UserEnv(
      1,
      true,
      @moonrds.value(Environment(Empty)),
      frame,
      @moonrds.value(Null),
    ),
    object=true,
    levels=@moonrds.S4_OBJECT_MASK,
    attrs=[("class", @moonrds.value(Strings([Some("EnvClass")])))],
  )
  let ext = @moonrds.value(
    ExternalPtr(
      2,
      @moonrds.value(Strings([Some("protected")])),
      @moonrds.value(Symbol("ptr_tag")),
    ),
  )
  let wr = @moonrds.value(WeakRef(3))
  let ns = @moonrds.value(Environment(Namespace([Some("stats")])))
  let pkg = @moonrds.value(Environment(Package([Some("package:stats")])))
  let persist = @moonrds.value(Environment(Persist([Some("custom_hook")])))
  let graph = @moonrds.value(
    List([
      env1,
      @moonrds.value(EnvRef(1)),
      ext,
      @moonrds.value(ExternalPtrRef(2)),
      wr,
      @moonrds.value(WeakRefRef(3)),
      ns,
      ns,
      pkg,
      pkg,
      persist,
      persist,
      @moonrds.value(Symbol("trailing_symbol")),
      @moonrds.value(Symbol("trailing_symbol")),
    ]),
  )
  for version in [2, 3] {
    let rt = @moonrds.read(@moonrds.write(graph, version~))
    assert_true(rt == graph)
    guard rt.data is List([e, ..]) else { fail("expected list") }
    assert_true(e.is_s4())
  }
}

///|
test "custom ALTREP preservation and S4-tagged ALTREP materialization" {
  // Custom non-base ALTREP descriptor round-trips losslessly.
  let info = @moonrds.pairlist([
    (None, @moonrds.value(Symbol("custom_vec"))),
    (None, @moonrds.value(Symbol("mypkg"))),
    (None, @moonrds.value(Integers([Some(14)]))),
  ])
  let state = @moonrds.value(Integers([Some(100), Some(200)]))
  let custom = @moonrds.value(
    Altrep(info, state),
    attrs=[("meta", @moonrds.value(Strings([Some("kept")])))],
    object=true,
    levels=@moonrds.S4_OBJECT_MASK,
  )
  let rt = @moonrds.read(@moonrds.write(custom))
  assert_true(rt == custom)
  assert_true(rt.is_s4())
}

///|
test "long-vector 64-bit length header obeys Limits.elements without OOM" {
  // Build raw XDR v3 stream with INTSXP (13), length = -1, hi = 0, lo = 3, elements [10, 20, 30].
  let valid_long = b"X\n\x00\x00\x00\x03\x00\x00\x00\x00\x00\x03\x05\x00\x00\x00\x00\x05UTF-8\x00\x00\x00\x0d\xff\xff\xff\xff\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x0a\x00\x00\x00\x14\x00\x00\x00\x1e"
  let decoded = @moonrds.read(valid_long)
  assert_true(decoded.data == Integers([Some(10), Some(20), Some(30)]))
  // Huge 64-bit length (hi = 1, lo = 0 = 2^32) must hit Limit before allocating.
  let huge_long = b"X\n\x00\x00\x00\x03\x00\x00\x00\x00\x00\x03\x05\x00\x00\x00\x00\x05UTF-8\x00\x00\x00\x0d\xff\xff\xff\xff\x00\x00\x00\x01\x00\x00\x00\x00"
  let rejected = Some(@moonrds.read(huge_long)) catch {
    @moonrds.Limit(_, _) => None
    _ => Some(@moonrds.value(Null))
  }
  assert_true(rejected is None)
  // NILSXP (0) decodes cleanly as Null.
  let nilsxp = b"X\n\x00\x00\x00\x02\x00\x00\x00\x00\x00\x02\x03\x00\x00\x00\x00\x00"
  assert_true(@moonrds.read(nilsxp).data == Null)
}
