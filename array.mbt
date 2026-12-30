///|
/// Retrieve an R array's dimensions and verify that they describe all cells.
pub fn Value::shape(self : Value) -> Array[Int32] raise RError {
  guard self.attr("dim") is Some({ data: Integers(dims), .. }) &&
    !dims.is_empty() else {
    raise Invalid("missing or empty dimensions")
  }
  let out = []
  let mut size = 1
  for d in dims {
    guard d is Some(n) && n >= 0 else {
      raise Invalid("negative or missing dimension")
    }
    if n > 0 && size > 2147483647 / n {
      raise Invalid("dimensions overflow")
    }
    size *= n
    out.push(n)
  }
  guard size == self.length() else {
    raise Invalid("dimensions disagree with storage")
  }
  out
}

///|
/// Zero-based subscripts, first axis varies fastest (R/Fortran order).
pub fn Value::offset(
  self : Value,
  indices : Array[Int32],
) -> Int32 raise RError {
  let dims = self.shape()
  guard indices.length() == dims.length() else {
    raise Invalid("rank mismatch")
  }
  let mut stride = 1
  let mut offset = 0
  for axis, i in indices {
    guard i >= 0 && i < dims[axis] else {
      raise Invalid("subscript out of bounds")
    }
    offset += i * stride
    stride *= dims[axis]
  }
  offset
}

///|
pub fn array(data : Data, dims : Array[Int32]) -> Value raise RError {
  guard data.is_vector() else { raise Invalid("expected vector storage") }
  let out = value(data, attrs=[
    ("dim", value(Integers(dims.map(fn(n) { Some(n) })))),
  ])
  ignore(out.shape())
  out
}

///|
fn Data::gather(self : Data, positions : Array[Int32]) -> Data raise RError {
  match self {
    Doubles(xs) => Doubles(positions.map(fn(i) { xs[i] }))
    Integers(xs) => Integers(positions.map(fn(i) { xs[i] }))
    Logicals(xs) => Logicals(positions.map(fn(i) { xs[i] }))
    Complex(xs) => Complex(positions.map(fn(i) { xs[i] }))
    Strings(xs) => Strings(positions.map(fn(i) { xs[i] }))
    List(xs) => List(positions.map(fn(i) { xs[i] }))
    Expression(xs) => Expression(positions.map(fn(i) { xs[i] }))
    Raw(xs) => Raw(Bytes::from_array(positions.map(fn(i) { xs[i] })))
    _ => raise Invalid("cannot index non-vector data")
  }
}

///|
/// Convert row-major input to the column-major representation expected by R.
pub fn matrix_rows(
  data : Data,
  nrow : Int32,
  ncol : Int32,
) -> Value raise RError {
  let m = array(data, [nrow, ncol])
  let order = [ for i in 0..<m.length() => i % nrow * ncol + i / nrow ]
  { ..m, data: data.gather(order), }
}

///|
/// Return an array in row-major order, without changing its attributes.
pub fn Value::row_major(self : Value) -> Data raise RError {
  let dims = self.shape()
  let order = [
    for i in 0..<self.length() => {
      let mut stride = self.length()
      let mut pos = 0
      let mut scale = 1
      for d in dims {
        stride /= d
        pos += i / stride % d * scale
        scale *= d
      }
      pos
    }
  ]
  self.data.gather(order)
}
