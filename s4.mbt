///|
/// Validated view of an R S4 object, covering both pure `S4SXP` (wire type 25)
/// instances and S4 classes extending a base R storage type (such as `numeric`,
/// `integer`, `list`, `character`, `environment`, or `closure`).
#derive(Debug, Eq)
pub struct S4Object {
  class_name : String
  package_name : String?
  slots : Array[(String, Value)]
  base_data : Data?
  source : Value
}

///|
/// Return `true` when the value carries R's `S4_OBJECT_MASK` flag or uses pure
/// `S4SXP` storage.
pub fn Value::is_s4(self : Value) -> Bool {
  (self.levels & S4_OBJECT_MASK) != 0 || self.data is S4
}

///|
/// Return the S4 class name and its optional defining package attribute.
pub fn Value::s4_class(self : Value) -> (String, String?)? {
  guard self.is_s4() else { return None }
  match self.attr("class") {
    Some({ data: Strings([Some(name), ..]), .. } as cls) => {
      let pkg = match cls.attr("package") {
        Some({ data: Strings([Some(p), ..]), .. }) => Some(p)
        _ => None
      }
      Some((name, pkg))
    }
    _ => None
  }
}

///|
/// Return all S4 slots (attributes other than `class`) in serialized order.
pub fn Value::s4_slots(self : Value) -> Array[(String, Value)] {
  let out = []
  for (name, v) in self.attrs {
    if name != "class" {
      out.push((name, v))
    }
  }
  out
}

///|
/// Look up one S4 slot by name.
pub fn Value::slot(self : Value, name : String) -> Value? {
  guard self.is_s4() && name != "class" else { return None }
  self.attr(name)
}

///|
/// Validate and project an S4 value into a structured `S4Object` view.
pub fn Value::as_s4(self : Value) -> S4Object raise RError {
  guard self.is_s4() else { raise Invalid("expected an S4 object") }
  guard self.s4_class() is Some((class_name, package_name)) && class_name != "" else {
    raise Invalid("expected S4 object with a non-empty class attribute")
  }
  let base_data : Data? = match self.data {
    S4 => None
    other => Some(other)
  }
  { class_name, package_name, slots: self.s4_slots(), base_data, source: self, }
}

///|
fn s4_class_attr(
  class_name : String,
  package_name : String?,
) -> Value raise RError {
  guard class_name != "" else { raise Invalid("S4 class name cannot be empty") }
  let cls_attrs : Array[(String, Value)] = match package_name {
    Some(pkg) => {
      guard pkg != "" else { raise Invalid("S4 package name cannot be empty") }
      [("package", value(Strings([Some(pkg)])))]
    }
    None => []
  }
  value(Strings([Some(class_name)]), attrs=cls_attrs)
}

///|
/// Construct a pure S4 object (`S4SXP`, wire type 25 with `S4_OBJECT_MASK`).
pub fn s4_object(
  class_name : String,
  slots : Array[(String, Value)],
  package_name~ : String? = None,
) -> Value raise RError {
  let attrs : Array[(String, Value)] = []
  let seen : Map[String, Bool] = Map([])
  for (name, val) in slots {
    guard name != "" && name != "class" else {
      raise Invalid("invalid S4 slot name")
    }
    guard !seen.contains(name) else {
      raise Invalid("duplicate S4 slot \{name}")
    }
    seen[name] = true
    attrs.push((name, val))
  }
  attrs.push(("class", s4_class_attr(class_name, package_name)))
  value(S4, attrs~, object=true, levels=S4_OBJECT_MASK)
}

///|
/// Construct an S4 object extending a base R storage type (for example
/// `contains = "numeric"` or `contains = "list"`), preserving `S4_OBJECT_MASK`.
pub fn s4_value(
  data : Data,
  class_name : String,
  slots : Array[(String, Value)],
  package_name~ : String? = None,
  extra_attrs~ : Array[(String, Value)] = [],
) -> Value raise RError {
  guard !(data is Null) && !(data is S4) else {
    raise Invalid("s4_value requires a non-NULL base R storage type")
  }
  let attrs : Array[(String, Value)] = []
  let seen : Map[String, Bool] = Map([])
  for (name, val) in extra_attrs {
    guard name != "" && name != "class" else {
      raise Invalid("invalid extra attribute name")
    }
    guard !seen.contains(name) else {
      raise Invalid("duplicate S4 attribute \{name}")
    }
    seen[name] = true
    attrs.push((name, val))
  }
  for (name, val) in slots {
    guard name != "" && name != "class" else {
      raise Invalid("invalid S4 slot name")
    }
    guard !seen.contains(name) else {
      raise Invalid("duplicate S4 slot \{name}")
    }
    seen[name] = true
    attrs.push((name, val))
  }
  attrs.push(("class", s4_class_attr(class_name, package_name)))
  value(data, attrs~, object=true, levels=S4_OBJECT_MASK)
}
