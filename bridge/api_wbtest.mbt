///|
test "bridge exposes a plain JSON row count and labels" {
  let bytes = process_r(example(), "inspect", "", 3, true)
  assert_true(bytes[0] == 0)
  let json = @json.parse(@utf8.decode(bytes[1:])[:])
  assert_true(json is { "rows": 3, "columns": [{ "name": "id", .. }, ..], .. })
  assert_true(process_r(example(), "select", "[\"missing\"]", 3, true)[0] == 1)
  assert_true(process_r(b"bad", "rewrite", "", 3, true)[0] == 1)
}
