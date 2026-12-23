///|
test "ordered factor with unused and missing levels" {
  let f = @moonrds.factor(
    [Some(2), None, Some(3)],
    [Some("low"), Some("high"), None],
    ordered=true,
  )
  let back = @moonrds.read(@moonrds.write(f)).as_factor()
  assert_true(back.ordered && back.labels() == [Some("high"), None, None])
  assert_true(back.codes[2] == Some(3) && back.codes[1] == None)
  assert_true(
    (Some(@moonrds.factor([Some(0)], [])) catch { _ => None }) is None,
  )
  assert_true(
    (Some(@moonrds.factor([], [Some("a"), Some("a")])) catch { _ => None })
    is None,
  )
}

///|
test "Date and POSIXct retain timezone, fractional seconds and NA" {
  let dt = @moonrds.dates([Number(-1.0), Missing])
  let ts = @moonrds.timestamps([Number(0.25), Missing], zone="Asia/Shanghai")
  let x = @moonrds.load(@moonrds.save([("dates", dt), ("timestamps", ts)]))
  assert_true(x == [("dates", dt), ("timestamps", ts)])
  assert_true(x[1].1.inherits("POSIXct") && x[1].1.inherits("POSIXt"))
}
