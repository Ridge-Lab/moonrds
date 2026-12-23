///|
fn main {
  let site = @moonrds.factor([Some(1), None, Some(2)], [
    Some("north"),
    Some("south"),
  ])
  let measurements = @moonrds.data_frame([
    ("site", site),
    ("count", @moonrds.value(Integers([Some(23), Some(0), None]))),
  ])
  let raw = @moonrds.write(measurements)
  let frame = @moonrds.read(raw).as_frame()
  let labels = frame.column("site").as_factor().labels()
  let summary = frame.select(["site"]).as_frame()
  println(
    "rows=\{frame.rows}, columns=\{frame.names.length()}, selected=\{summary.names[0]}",
  )
  println(
    @json.to_json(
      labels.map(fn(x) {
        match x {
          Some(s) => Json::string(s)
          None => Json::null()
        }
      }),
    ).stringify(),
  )
}
