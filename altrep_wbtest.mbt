///|
/// R 4.6 serialize(1:5, NULL, version=3), including both class symbols.
test "real compact sequence and logical allocation budget" {
  let raw = b"X\n\x00\x00\x00\x03\x00\x04\x06\x00\x00\x03\x05\x00\x00\x00\x00\x05UTF-8\x00\x00\x00\xee\x00\x00\x00\x02\x00\x00\x00\x01\x00\x04\x00\x09\x00\x00\x00\x0ecompact_intseq\x00\x00\x00\x02\x00\x00\x00\x01\x00\x04\x00\x09\x00\x00\x00\x04base\x00\x00\x00\x02\x00\x00\x00\x0d\x00\x00\x00\x01\x00\x00\x00\x0d\x00\x00\x00\xfe\x00\x00\x00\x0e\x00\x00\x00\x03\x40\x14\x00\x00\x00\x00\x00\x00\x3f\xf0\x00\x00\x00\x00\x00\x00\x3f\xf0\x00\x00\x00\x00\x00\x00\x00\x00\x00\xfe"
  assert_true(
    read(raw).data == Integers([Some(1), Some(2), Some(3), Some(4), Some(5)]),
  )
  assert_true(
    (Some(read(raw, max={ ..limits(), elements: 8, })) catch { _ => None })
    is None,
  )
}

///|
test "compact real and integer sequence validation" {
  let (r, _) = Reader::begin(sample(b""), limits())
  assert_true(
    r.sequence(Integers([Some(2), Some(1), Some(-1)]), false) ==
    Doubles([Number(1.0), Number(0.0)]),
  )
  for
    state in [
      Doubles([Number(2.5), Number(1.0), Number(1.0)]),
      Integers([Some(2), Some(2147483647), Some(1)]),
      Doubles([Number(2.0), Missing, Number(-1.0)]),
    ] {
    assert_true((Some(r.sequence(state, true)) catch { _ => None }) is None)
  }
}
