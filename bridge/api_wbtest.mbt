///|
test "bridge exposes a plain JSON row count and labels" {
  let bytes = process_r(example(), "inspect", "", 3, true)
  assert_true(bytes[0] == 0)
  let json = @json.parse(@utf8.decode(bytes[1:])[:])
  assert_true(json is { "rows": 3, "columns": [{ "name": "id", .. }, ..], .. })
  assert_true(process_r(example(), "select", "[\"missing\"]", 3, true)[0] == 1)
  let out = process_r(example(), "positions", "[1,0]", 2, false)
  assert_true(
    out[0] == 0 &&
    @moonrds.read(out[1:].to_owned()).as_frame().names == ["site", "id"],
  )
  assert_true(process_r(b"bad", "rewrite", "", 3, true)[0] == 1)
  let s4_bytes = process_r(example_s4(), "inspect", "", 3, true)
  assert_true(s4_bytes[0] == 0)
  let s4_json = @json.parse(@utf8.decode(s4_bytes[1:])[:])
  assert_true(
    s4_json is { "object": { "storage": "list", "length": 2, .. }, .. },
  )
}
