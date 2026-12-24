#!/usr/bin/env bash
# Bumps the version in all files listed in PROJECT.md → Project-Specific Configuration → Version files.
# Usage: talaka/shared/project/tools/bump-version.sh [patch|minor]  (from project root)
#   patch — increments Z in X.Y.Z  (Cmok agent calls before each build)
#   minor — increments Y, resets Z  (Zlydni agent calls before commit)
# Run from project root.

set -euo pipefail

TYPE="${1:-patch}"
if [[ "$TYPE" != "patch" && "$TYPE" != "minor" ]]; then
  echo "Usage: $0 [patch|minor]" >&2
  exit 1
fi

# shellcheck source=../../lifecycle/tools/artefacts-dir.sh
source "$(cd "$(dirname "$0")/../../lifecycle/tools" && pwd)/artefacts-dir.sh"
# shellcheck source=project-md.sh
source "$(dirname "$0")/project-md.sh"
kit_resolve_artefacts_dir "$PWD"   # run from the project root
PROJECT_MD="${PROJECT_MD:-${ARTEFACTS_DIR:-.tlk}/PROJECT.md}"
if [ ! -f "$PROJECT_MD" ]; then
  echo "Error: $PROJECT_MD not found. Run from project root." >&2
  exit 1
fi


VERSION_LINE=$(md_field "Version files:" "$PROJECT_MD")

if [ -z "$VERSION_LINE" ]; then
  echo "Error: 'Version files:' not found in $PROJECT_MD." >&2
  exit 1
fi

if [[ "$VERSION_LINE" == *"<"* ]]; then
  echo "Error: Version files still has a placeholder in $PROJECT_MD — fill in the config first." >&2
  exit 1
fi

if [[ "$VERSION_LINE" == "none" ]]; then
  echo "Version files: none — nothing to bump."
  exit 0
fi

# bump_file FILE — one version per file: "version": "X.Y.Z" in JSON, the
# top-level version = "X.Y.Z" in TOML (pyproject.toml, Cargo.toml).
bump_file() {
  local file="${1// /}" find sub current major minor patch new_version new_key
  case "$file" in
    *.toml) find='^version[[:space:]]*=' sub='^version[[:space:]]*=[[:space:]]*' new_key='version = ' ;;
    *)      find='"version"'             sub='"version": '                       new_key='"version": ' ;;
  esac

  if [ ! -f "$file" ]; then
    echo "  SKIP $file — file not found"
    return
  fi
  current=$(grep -m1 "$find" "$file" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)
  if [ -z "$current" ]; then
    echo "  SKIP $file — no version (X.Y.Z) found"
    return
  fi

  IFS='.' read -r major minor patch <<< "$current"
  if [ "$TYPE" = patch ]; then new_version="$major.$minor.$((patch + 1))"
  else new_version="$major.$((minor + 1)).0"; fi

  # -i.bak + rm is portable: a bare -i differs between GNU and BSD sed.
  sed -i.bak "s/$sub\"${current//./\\.}\"/$new_key\"$new_version\"/" "$file"
  rm -f "$file.bak"
  echo "  $file: $current → $new_version"
}

echo "Bumping $TYPE version..."

IFS=',' read -ra FILES <<< "$VERSION_LINE"
for f in "${FILES[@]}"; do
  bump_file "$f"
done

echo "Done."
