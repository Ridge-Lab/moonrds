///|
test "non-square raw matrix and three-dimensional tensor layout" {
  let m = @moonrds.matrix_rows(Raw(b"abcdef"), 2, 3)
  assert_true(m.data == Raw(b"adbecf"))
  assert_true(@moonrds.read(@moonrds.write(m)).row_major() == Raw(b"abcdef"))
  let cube = @moonrds.array(Raw(b"abcdefgh"), [2, 2, 2])
  assert_true(cube.offset([0, 1, 1]) == 6)
  assert_true(cube.row_major() == Raw(b"aecgbfdh"))
}

///|
test "degenerate dimensions, rank and arithmetic overflow" {
  assert_true(@moonrds.matrix_rows(Raw(b""), 0, 3).row_major() == Raw(b""))
  let cube = @moonrds.array(Raw(b"x"), [1])
  for bad in [[-1], [1], [], [0, 0]] {
    assert_true((Some(cube.offset(bad)) catch { _ => None }) is None)
  }
  for dims in [[65536, 65536], [2, 3], [-1], []] {
    assert_true(
      (Some(@moonrds.array(Raw(b""), dims)) catch { _ => None }) is None,
    )
  }
}
