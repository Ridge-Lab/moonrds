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
  let sensor = @moonrds.s4_object(
    "Sensor",
    [
      ("id", @moonrds.value(Integers([Some(101)]))),
      ("unit", @moonrds.value(Strings([Some("hPa")]))),
    ],
    package_name=Some(".GlobalEnv"),
  )
  let sensor_rt = @moonrds.read(@moonrds.write(sensor)).as_s4()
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
  println(
    "s4=\{sensor_rt.class_name}, slots=\{sensor_rt.slots.length()}, is_s4=\{sensor_rt.source.is_s4()}",
  )
}
