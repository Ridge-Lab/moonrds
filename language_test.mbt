///|
test "retain formula attributes before a nested unevaluated call" {
  let term = @moonrds.value(
    Call(@moonrds.value(Symbol("log")), [
      (Some("x"), @moonrds.value(Symbol("height"))),
    ]),
  )
  let formula = @moonrds.value(
    Call(@moonrds.value(Symbol("~")), [(None, term)]),
    object=true,
    attrs=[
      ("class", @moonrds.value(Strings([Some("formula")]))),
      (".Environment", @moonrds.value(Environment(Empty))),
    ],
  )
  assert_true(@moonrds.read(@moonrds.write(formula)) == formula)
}
