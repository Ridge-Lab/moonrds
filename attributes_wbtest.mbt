///|
test "read named raw vector and reject missing symbol references" {
  let obj = sample(
    b"\x00\x00\x02\x18\x00\x00\x00\x01x\x00\x00\x04\x02\x00\x00\x00\x01\x00\x04\x00\x09\x00\x00\x00\x05names\x00\x00\x00\x10\x00\x00\x00\x01\x00\x04\x00\x09\x00\x00\x00\x01A\x00\x00\x00\xfe",
  )
  let x = read(obj)
  assert_true(x.attr("names") == Some(value(Strings([Some("A")]))))
  assert_true(
    (Some(
      read(
        sample(
          b"\x00\x00\x02\x18\x00\x00\x00\x00\x00\x00\x04\x02\x00\x00\x01\xff",
        ),
      ),
    ) catch {
      _ => None
    })
    is None,
  )
}

///|
test "workspace and single-object envelopes are not interchangeable" {
  let buf = @buffer.Buffer()
  write_header(buf, 3, true)
  buf.write_int_be(254)
  assert_true(load(buf.to_bytes()).is_empty())
  assert_true((Some(read(buf.to_bytes())) catch { _ => None }) is None)
  assert_true(
    (Some(load(sample(b"\x00\x00\x00\xfe"))) catch { _ => None }) is None,
  )
}
