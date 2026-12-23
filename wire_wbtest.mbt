///|
test "wire: v2 and v3, workspace prefix, gzip" {
  for version in [2, 3] {
    for workspace in [true, false] {
      let buf = @buffer.Buffer()
      write_header(buf, version, workspace)
      let raw = buf.to_bytes()
      let h = header(@gzip.compress(raw[:]))
      assert_true(
        h.compressed && h.workspace == workspace && h.version == version,
      )
      for i in 0..<raw.length() {
        assert_true(
          (Some(header(raw[:i].to_owned())) catch { _ => None }) is None,
        )
      }
    }
  }
}

///|
test "wire: mismatched, unsupported and over-budget headers" {
  assert_true(
    (Some(header(b"RDX2\nX\n\x00\x00\x00\x03")) catch { _ => None }) is None,
  )
  assert_true((Some(header(b"A\n")) catch { _ => None }) is None)
  assert_true((Some(header(b"\x1f\x8b")) catch { _ => None }) is None)
  assert_true(
    (Some(header(b"abcdef", max={ ..limits(), bytes: 2, })) catch { _ => None })
    is None,
  )
}
