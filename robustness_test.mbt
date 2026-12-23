///|
fn varied(seed : Int32) -> @moonrds.Value raise @moonrds.RError {
  let n = seed % 29
  let xs = Array::makei(n, fn(i) {
    if (seed + i) % 7 == 0 {
      None
    } else {
      Some((i - 5) * seed)
    }
  })
  let cats = Array::makei(n, fn(i) {
    if i % 6 == 0 {
      None
    } else {
      Some(1 + (i + seed) % 3)
    }
  })
  @moonrds.data_frame([
    ("Δ", @moonrds.value(Integers(xs))),
    (
      "when",
      @moonrds.dates(
        xs.map(fn(x) {
          match x {
            None => Missing
            Some(i) => Number(i.to_double())
          }
        }),
      ),
    ),
    (
      "class",
      @moonrds.factor(
        cats,
        [Some("a"), Some("汉"), Some("c")],
        ordered=seed % 2 == 0,
      ),
    ),
    ("ok", @moonrds.value(Logicals(xs.map(fn(x) { x.map(fn(i) { i > 0 }) })))),
    (
      "seq",
      @moonrds.value(Raw(Bytes::makei(n, fn(i) { (i + seed).to_byte() }))),
    ),
  ])
}

///|
test "generated tables agree with eager and deferred reads across wire options" {
  for seed in 0..<96 {
    let v = varied(seed)
    let raw = @moonrds.write(v, version=2 + seed % 2, gzip=seed % 4 < 2)
    let decoded = @moonrds.read(raw)
    assert_true(decoded == v)
    let frame = decoded.as_frame()
    let keys = [frame.names[seed % 5], frame.names[(seed + 2) % 5]]
    assert_true(@moonrds.index_frame(raw).select(keys) == frame.select(keys))
  }
}

///|
test "every proper prefix of raw, compressed and workspace inputs fails" {
  let v = varied(3)
  for
    bytes in [
      @moonrds.write(v, gzip=false),
      @moonrds.write(v),
      @moonrds.save([("x", v)]),
    ] {
    for n in 0..<bytes.length() {
      let trunc = bytes[:n].to_owned()
      assert_true((Some(@moonrds.decode(trunc)) catch { _ => None }) is None)
    }
  }
}

///|
test "deterministic mutation sweep: no traps, accepted frames must agree" {
  let v = varied(5)
  let raw = @moonrds.write(v, gzip=false)
  for i in 0..<raw.length() {
    for bit in [0, 3, 7] {
      let bytes = raw.to_array()
      bytes[i] = (bytes[i].to_int() ^ (1 << bit)).to_byte()
      let sample = Bytes::from_array(bytes)
      let max : @moonrds.Limits = {
        bytes: 10000,
        depth: 24,
        nodes: 256,
        elements: 1000,
      }
      let f = Some(@moonrds.read(sample, max~).as_frame()) catch { _ => None }
      let idx = Some(@moonrds.index_frame(sample, max~)) catch { _ => None }
      match (f, idx) {
        (Some(a), Some(b)) => {
          assert_true(a.rows == b.rows && a.names == b.names)
          for j, col in a.columns {
            let projected = b.column_at(j)
            // A mutated NA payload can turn into NaN. IEEE NaN != NaN.
            if projected != col &&
              @moonrds.write(projected, gzip=false) !=
              @moonrds.write(col, gzip=false) {
              fail("mismatch at \{i} bit \{bit} column \{j}")
            }
          }
        }
        (None, None) => ()
        _ => fail("decoder disagreement at \{i} bit \{bit}")
      }
    }
  }
}

///|
test "nested containers, element and node budgets are cumulative" {
  let mut v = @moonrds.value(Null)
  for _ in 0..<40 {
    v = @moonrds.value(List([v]))
  }
  let raw = @moonrds.write(v)
  for
    max in [
      { ..@moonrds.limits(), depth: 12, },
      { ..@moonrds.limits(), nodes: 12, },
      { ..@moonrds.limits(), elements: 12, },
      { ..@moonrds.limits(), bytes: 100, },
    ] {
    assert_true((Some(@moonrds.read(raw, max~)) catch { _ => None }) is None)
  }
  let large = @moonrds.write(@moonrds.value(Raw(Bytes::make(16384, 0))))
  assert_true(large.length() < 512)
  assert_true(
    (Some(@moonrds.read(large, max={ ..@moonrds.limits(), bytes: 512, })) catch {
      _ => None
    })
    is None,
  )
}

///|
test "a cycle created through mutable arrays terminates with a typed error" {
  let xs = []
  let v = @moonrds.value(List(xs))
  xs.push(v)
  let rejected = (Some(@moonrds.write(v)) catch { _ => None }) is None
  xs.clear()
  assert_true(rejected)
}
