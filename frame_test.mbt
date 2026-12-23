///|
test "project and reorder a real-shaped frame without losing metadata" {
  let f = @moonrds.factor([Some(1), None], [Some("东"), Some("西")])
  let v = @moonrds.data_frame(
    [("when", @moonrds.dates([Missing, Number(1.0)])), ("category", f)],
    row_names=@moonrds.value(Strings([Some("01"), Some("02")])),
  )
  let t = @moonrds.read(@moonrds.write(v)).as_frame()
  let s = t.select(["category", "when"]).as_frame()
  assert_true(s.names == ["category", "when"] && s.column("category") == f)
  assert_true(s.row_names == t.row_names && s.project([]).as_frame().rows == 2)
  assert_true((Some(t.column("unknown")) catch { _ => None }) is None)
}

///|
test "duplicate labels require positions and invalid frames fail" {
  let x = @moonrds.value(Raw(b"a"))
  let f = @moonrds.data_frame([("x", x), ("x", x)]).as_frame()
  assert_true((Some(f.column("x")) catch { _ => None }) is None)
  assert_true(f.project([1]).as_frame().column("x") == x)
  assert_true((Some(f.project([-1])) catch { _ => None }) is None)
  assert_true(
    (Some(@moonrds.data_frame([("x", x), ("y", @moonrds.value(Raw(b"")))])) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(
      @moonrds.data_frame(
        [],
        row_names=@moonrds.value(Strings([Some("x"), Some("x")])),
      ),
    ) catch {
      _ => None
    })
    is None,
  )
}

///|
test "matrix columns have first-axis row count" {
  let m = @moonrds.matrix_rows(Raw(b"abcdef"), 2, 3)
  let t = @moonrds.data_frame([("mat", m), ("id", @moonrds.value(Raw(b"xy")))])
  assert_true(t.as_frame().rows == 2)
}
