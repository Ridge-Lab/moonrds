///|
test "roundtrip atomic, complex, raw and missing in nested attributes" {
  let a = @moonrds.value(Strings([Some("月亮"), None, Some(""), Some("NA")]))
  let vals = [
    @moonrds.value(Null),
    @moonrds.value(Integers([None, Some(-7)])),
    @moonrds.value(Logicals([Some(true), None, Some(false)])),
    a,
    @moonrds.value(Doubles([Missing, Number(1.125)])),
    @moonrds.value(Raw(b"\x00\x01\xff")),
    @moonrds.value(Complex([(Number(1.0), Missing)]), attrs=[("label", a)]),
  ]
  let v = @moonrds.value(List(vals), attrs=[("label", a)])
  for version in [2, 3] {
    for gzip in [true, false] {
      assert_true(@moonrds.read(@moonrds.write(v, version~, gzip~)) == v)
      let ws = [("one", v), ("two", v)]
      assert_true(@moonrds.load(@moonrds.save(ws, version~, gzip~)) == ws)
    }
  }
}

///|
test "reject invalid values before sending them to R" {
  for
    x in [
      @moonrds.value(Integers([Some(-2147483648)])),
      @moonrds.value(Strings([Some("a\u0000b")])),
      @moonrds.value(Null, object=true),
    ] {
    assert_true((Some(@moonrds.write(x)) catch { _ => None }) is None)
  }
}
