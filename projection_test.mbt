///|
test "late names and shared symbols survive skipping fixed-width columns" {
  let frame = @moonrds.data_frame([
    ("int", @moonrds.value(Integers([None, Some(-1)]))),
    ("group", @moonrds.factor([Some(2), Some(1)], [Some("a"), Some("b")])),
    ("real", @moonrds.value(Doubles([Number(1.2), Missing]))),
    (
      "complex",
      @moonrds.value(Complex([(Missing, Missing), (Number(2.0), Number(3.0))])),
    ),
    ("bytes", @moonrds.value(Raw(b"\x00\xff"))),
    ("labels", @moonrds.value(Strings([Some("z"), None]))),
  ])
  for version in [2, 3] {
    for gzip in [true, false] {
      let bytes = @moonrds.write(frame, version~, gzip~)
      let idx = @moonrds.index_frame(bytes)
      assert_true(idx.rows == 2 && idx.deferred_bytes == 58)
      for i, col in frame.as_frame().columns {
        assert_true(idx.column_at(i) == col)
      }
      for
        keys in [
          [],
          ["group", "real"],
          ["bytes", "complex", "int", "int"],
          idx.names,
        ] {
        assert_true(idx.select(keys) == frame.as_frame().select(keys))
      }
      assert_true((Some(idx.select(["bad"])) catch { _ => None }) is None)
      assert_true((Some(idx.column_at(-1)) catch { _ => None }) is None)
    }
  }
}

///|
test "index rejects ragged data even when column would not be selected" {
  let x = @moonrds.value(Raw(b"abc"))
  let frame = @moonrds.data_frame([("x", x), ("y", x)])
  let ragged = { ..frame, data: List([x, @moonrds.value(Raw(b"ab"))]), }
  assert_true(
    (Some(@moonrds.index_frame(@moonrds.write(ragged))) catch { _ => None })
    is None,
  )
}

///|
test "100000 rows, six numeric columns: only materialize the requested data" {
  let a = @moonrds.value(
    Doubles(Array::makei(100000, fn(i) { Number(i.to_double()) })),
  )
  let f = @moonrds.data_frame([ for i in 0..<6 => (i.to_string(), a) ])
  let bytes = @moonrds.write(f, gzip=false)
  let idx = @moonrds.index_frame(bytes)
  assert_true(idx.deferred_bytes == 4800000 && idx.rows == 100000)
  assert_true(idx.select(["4"]).as_frame().column("4") == a)
}
