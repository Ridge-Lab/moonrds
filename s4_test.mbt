///|
test "S4SXP wire format, slot access and v2/v3 roundtrip" {
  let obj = @moonrds.s4_object(
    "Sample",
    [
      ("id", @moonrds.value(Integers([Some(1), None, Some(3)]))),
      ("label", @moonrds.value(Strings([Some("月亮"), None]))),
      ("when", @moonrds.dates([Number(0.0), Missing])),
    ],
    package_name=Some(".GlobalEnv"),
  )
  assert_true(obj.is_s4())
  assert_true(obj.levels == @moonrds.S4_OBJECT_MASK)
  assert_true(obj.s4_class() == Some(("Sample", Some(".GlobalEnv"))))
  assert_true(
    obj.slot("id") == Some(@moonrds.value(Integers([Some(1), None, Some(3)]))),
  )
  assert_true(obj.slot("class") is None)
  // Verify exact XDR v2 root flags word for S4SXP:
  // 25 (S4SXP) | 256 (IS_OBJECT) | 512 (HAS_ATTR) | (16 << 12) (S4_OBJECT_MASK) = 0x00010319.
  let raw_v2 = @moonrds.write(obj, version=2, gzip=false)
  assert_true(raw_v2[14:18].to_owned() == b"\x00\x01\x03\x19")
  for version in [2, 3] {
    for gzip in [true, false] {
      let decoded = @moonrds.read(@moonrds.write(obj, version~, gzip~))
      assert_true(decoded == obj)
      assert_true(decoded.is_s4())
      let view = decoded.as_s4()
      assert_true(view.class_name == "Sample")
      assert_true(view.package_name == Some(".GlobalEnv"))
      assert_true(view.base_data is None)
      assert_true(view.slots.length() == 3)
    }
  }
  let prof = obj.profile()
  assert_true(prof.samples == ["@id", "@label", "@when"])
}

///|
test "S4 extending base R types preserves S4_OBJECT_MASK and payload" {
  let measured = @moonrds.s4_value(
    Doubles([Number(1.5), Missing, Number(4.25)]),
    "Measured",
    [("unit", @moonrds.value(Strings([Some("m/s")])))],
    package_name=Some("metrics"),
  )
  let raw_v2 = @moonrds.write(measured, version=2, gzip=false)
  // 14 (REALSXP) | 256 | 512 | (16 << 12) = 0x0001030e.
  assert_true(raw_v2[14:18].to_owned() == b"\x00\x01\x03\x0e")
  for version in [2, 3] {
    let rt = @moonrds.read(@moonrds.write(measured, version~))
    assert_true(rt == measured)
    let view = rt.as_s4()
    assert_true(view.class_name == "Measured")
    assert_true(view.package_name == Some("metrics"))
    assert_true(
      view.base_data == Some(Doubles([Number(1.5), Missing, Number(4.25)])),
    )
    assert_true(rt.slot("unit") == Some(@moonrds.value(Strings([Some("m/s")]))))
  }
  let mat_s4 = @moonrds.s4_value(
    Integers([Some(1), Some(2), Some(3), Some(4)]),
    "DenseGrid",
    [("note", @moonrds.value(Strings([Some("2x2")])))],
    extra_attrs=[("dim", @moonrds.value(Integers([Some(2), Some(2)])))],
  )
  let mat_rt = @moonrds.read(@moonrds.write(mat_s4))
  assert_true(mat_rt == mat_s4)
  assert_true(mat_rt.shape() == [2, 2])
  assert_true(mat_rt.as_s4().class_name == "DenseGrid")
}

///|
test "nested S4 objects inside lists, data frames and RData workspaces" {
  let inner = @moonrds.s4_object("Inner", [
    ("score", @moonrds.value(Doubles([Number(9.5)]))),
  ])
  let outer = @moonrds.s4_value(
    List([inner]),
    "Outer",
    [
      ("child", inner),
      (
        "cat",
        @moonrds.factor(
          [Some(1), None],
          [Some("ok"), Some("warn")],
          ordered=true,
        ),
      ),
    ],
    package_name=Some(".GlobalEnv"),
  )
  let df = @moonrds.data_frame([
    ("id", @moonrds.value(Integers([Some(1), Some(2)]))),
    ("obj", @moonrds.value(List([inner, outer]))),
  ])
  let ws = [("outer", outer), ("df", df)]
  for version in [2, 3] {
    let loaded = @moonrds.load(@moonrds.save(ws, version~))
    assert_true(loaded == ws)
    assert_true(loaded[0].1.as_s4().slot_count_check(2))
    let f = loaded[1].1.as_frame()
    guard f.column("obj").data is List([first, second]) else {
      fail("expected list column of S4 objects")
    }
    assert_true(first.is_s4() && second.is_s4())
  }
}

///|
fn @moonrds.S4Object::slot_count_check(
  self : @moonrds.S4Object,
  expected : Int32,
) -> Bool {
  self.slots.length() == expected
}

///|
test "S4 validation rejects malformed class names, slots and non-S4 values" {
  let plain = @moonrds.value(Integers([Some(1)]))
  assert_true(!plain.is_s4())
  assert_true(plain.s4_class() is None)
  assert_true((Some(plain.as_s4()) catch { _ => None }) is None)
  let s4_no_class = @moonrds.value(
    S4,
    object=true,
    levels=@moonrds.S4_OBJECT_MASK,
  )
  assert_true(s4_no_class.is_s4())
  assert_true((Some(s4_no_class.as_s4()) catch { _ => None }) is None)
  let bad_cases : Array[Bool] = [
    (Some(@moonrds.s4_object("", [])) catch { _ => None }) is None,
    (Some(@moonrds.s4_object("A", [("class", plain)])) catch { _ => None })
    is None,
    (Some(@moonrds.s4_object("A", [("x", plain), ("x", plain)])) catch {
      _ => None
    })
    is None,
    (Some(@moonrds.s4_object("A", [], package_name=Some(""))) catch {
      _ => None
    })
    is None,
    (Some(@moonrds.s4_value(Null, "A", [])) catch { _ => None }) is None,
    (Some(@moonrds.s4_value(S4, "A", [])) catch { _ => None }) is None,
  ]
  for rejected in bad_cases {
    assert_true(rejected)
  }
}
