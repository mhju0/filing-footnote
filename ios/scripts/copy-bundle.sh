#!/bin/bash
set -euo pipefail

source="${FOOTNOTE_BUNDLE:-$SRCROOT/Footnote/Resources/footnote.sqlite}"
fixture="$SRCROOT/FootnoteKit/Tests/FootnoteKitTests/Fixtures/footnote.sqlite"

# Schema four predates sentence sources. The checked-in fixture describes the current columns.
has_reader_schema() {
  local version columns required actual missing integrity
  [[ -f "$1" ]] || return 1
  version="$(/usr/bin/sqlite3 -readonly "$1" 'SELECT schema_version FROM build_meta' 2>/dev/null)" || return 1
  [[ "$version" == 4 || "$version" == 5 ]] || return 1
  columns="SELECT t.name || '.' || c.name FROM sqlite_schema AS t, pragma_table_info(t.name) AS c
    WHERE t.type = 'table' AND t.name NOT LIKE 'sqlite_%'
      AND ($version = 5 OR (t.name <> 'summary_sources' AND (t.name <> 'build_meta' OR c.name <> 'aligner_version')))
    ORDER BY 1 COLLATE BINARY"
  required="$(/usr/bin/sqlite3 -readonly "$fixture" "$columns")" || return 1
  actual="$(/usr/bin/sqlite3 -readonly "$1" "$columns" 2>/dev/null)" || return 1
  missing="$(LC_ALL=C comm -23 <(printf '%s\n' "$required") <(printf '%s\n' "$actual"))" || return 1
  [[ -n "$required" && -z "$missing" ]] || return 1
  integrity="$(/usr/bin/sqlite3 -readonly "$1" 'PRAGMA quick_check; PRAGMA foreign_key_check;' 2>/dev/null)" || return 1
  [[ "$integrity" == ok ]]
}

if ! has_reader_schema "$source"; then
  if [[ "$CONFIGURATION" != Debug || -n "${FOOTNOTE_BUNDLE:-}" ]]; then
    echo "error: the selected data bundle is missing, damaged, or has an incompatible schema: $source"
    exit 1
  fi
  echo "warning: no compatible local data bundle at $source; using the FootnoteKit development fixture"
  source="$fixture"
  has_reader_schema "$source" || { echo "error: the development fixture is unreadable"; exit 1; }
fi

if [[ "$CONFIGURATION" == Release ]]; then
  meta="$(/usr/bin/sqlite3 -readonly -separator ' ' "$source" 'SELECT allow_unapproved, preview FROM build_meta')"
  case "$meta" in
    "0 0") ;;
    "0 1")
      if [[ "${FOOTNOTE_CHANNEL:-}" != testflight ]]; then
        echo "error: a preview bundle is only accepted on the internal TestFlight channel"
        exit 1
      fi ;;
    *) echo "error: a Release build requires owner-approved data and valid release metadata"; exit 1 ;;
  esac
fi

destination="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/footnote.sqlite"
mkdir -p "$(dirname "$destination")"
cp "$source" "$destination"

if [[ "$CONFIGURATION" == Debug ]]; then
  metadata="$(/usr/bin/sqlite3 -readonly "$destination" \
    'SELECT schema_version, data_as_of, (SELECT count(*) FROM companies), (SELECT count(*) FROM filings) FROM build_meta')"
  echo "note: Footnote Debug bundle (schema|edition|companies|filings) $metadata"
fi
