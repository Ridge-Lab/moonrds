///|
test "profile keeps literal NA, NA level, missing code and NaN distinct" {
  let s = @moonrds.value(Strings([Some("NA"), None])).profile()
  assert_true(s.samples == ["\"NA\"", "NA"] && s.missing == 1)
  let f = @moonrds.factor([None, Some(1)], [None]).profile()
  assert_true(f.samples == ["NA", "<NA level>"] && f.missing == 1)
  let d = @moonrds.value(
    Doubles([
      Missing,
      Number(0.0 / 0.0),
      Number(-1.0 / 0.0),
      Number(3.0),
      Number(-4.0),
    ]),
  ).profile()
  assert_true(d.missing == 1 && d.nan == 1 && d.infinite == 1)
  assert_true(d.minimum == Some(-4.0) && d.maximum == Some(3.0))
}

///|
test "profile complex, raw and logical values with preview disabled" {
  let z = @moonrds.value(Complex([(Missing, Number(1.0)), (Missing, Missing)]))
  assert_true(z.profile().missing == 2)
  assert_true(
    @moonrds.value(Raw(b"abcd")).profile(preview=2).samples.length() == 2,
  )
  assert_true(
    @moonrds.value(Logicals([None])).profile(preview=0).samples.is_empty(),
  )
  assert_true((Some(z.profile(preview=101)) catch { _ => None }) is None)
}
