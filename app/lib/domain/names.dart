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

/// The longest names that the database takes.
const maxProjectName = 80, maxTagName = 40;

/// And the longest title and text of an item.
const maxTitle = 500, maxBody = 100000;

/// Whether the database takes [name]; a longer or a blank one is no token of quick-add (CAP-003). Counted as it counts.
bool nameFits(String name, {required bool isTag}) {
  final text = name.trim();
  return text.isNotEmpty && text.runes.length <= (isTag ? maxTagName : maxProjectName);
}

/// Why a name typed for a project or a tag is refused.
enum NameProblem { empty, tooLong, notOneWord, taken }

/// What is wrong with [name] for the row [by] or a new one, or null (TSK-005, TSK-006).
NameProblem? nameProblem(Map<String, String> names, String name, {String? by, required bool isTag}) {
  final text = name.trim();
  if (text.isEmpty) return NameProblem.empty;
  if (!nameFits(text, isTag: isTag)) return NameProblem.tooLong;
  if (isTag && text.contains(RegExp(r'\s'))) return NameProblem.notOneWord;
  return isNameTaken(names, text, by: by) ? NameProblem.taken : null;
}

/// The nine colours of a project, in the order of the choice.
enum ProjectColor { slate, red, orange, amber, green, teal, blue, violet, pink }

/// Whether [name] would clash when given to the row [by], or to a new one.
bool isNameTaken(Map<String, String> names, String name, {String? by}) =>
    idOfName({...names}..remove(by), name) != null;
