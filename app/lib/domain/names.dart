/// The id of the project or tag with this name, or null (TSK-005, TSK-006). [names] maps ids to names.
///
/// Compared here and not in the database, which folds unaccented letters only.
String? idOfName(Map<String, String> names, String name) {
  final wanted = name.toLowerCase();
  for (final MapEntry(key: id, value: other) in names.entries) {
    if (other.toLowerCase() == wanted) return id;
  }
  return null;
}

/// Whether [name] would clash when given to the row [by], or to a new one.
bool isNameTaken(Map<String, String> names, String name, {String? by}) =>
    idOfName({...names}..remove(by), name) != null;
