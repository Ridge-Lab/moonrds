///|
fn sample(body : Bytes) -> Bytes raise RError {
  let buf = @buffer.Buffer()
  write_header(buf, 2, false)
  buf.write_bytesview(body[:])
  buf.to_bytes()
}

///|
test "R numeric NA vs NaN including quieted NA" {
  let v = read(
    sample(
      b"\x00\x00\x00\x0e\x00\x00\x00\x03\x7f\xf0\x00\x00\x00\x00\x07\xa2\x7f\xf8\x00\x00\x00\x00\x07\xa2\x7f\xf8\x00\x00\x00\x00\x00\x00",
    ),
  )
  guard v.data is Doubles([Missing, Missing, Number(n)]) else {
    fail("NA decoded as ordinary NaN")
  }
  assert_true(n.is_nan())
}

///|
test "reject huge declarations before allocating" {
  for
    payload in [
      b"\x00\x00\x00\x13\x7f\xff\xff\xff", b"\x00\x00\x00\x0d\x00\x00\x00\x03", b"\x00\x00\x00\x0a\x00\x00\x00\x01\x00\x00\x00\x02",
      b"\x00\x00\x00\xfe\x00",
    ] {
    assert_true((Some(read(sample(payload))) catch { _ => None }) is None)
  }
}

///|
test "decode latin1 and NA string" {
  let v = read(
    sample(
      b"\x00\x00\x00\x10\x00\x00\x00\x02\x00\x00\x40\x09\x00\x00\x00\x01\xe9\x00\x00\x00\x09\xff\xff\xff\xff",
    ),
  )
  assert_true(v.data == Strings([Some("é"), None]))
}
