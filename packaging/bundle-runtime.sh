#!/bin/bash
set -euo pipefail

ROOT="$1"
BIN="$2"
LIB="$3"
PAPPL_STAGE="$4"
OPENSSL_PREFIX="$5"
LIBUSB_PREFIX="$6"

is_system_dependency() {
  case "$1" in
    /usr/lib/*|/System/Library/*) return 0 ;;
    *) return 1 ;;
  esac
}

resolve_dependency() {
  dep="$1"
  owner="$2"
  case "$dep" in
    @rpath/*)
      name="$(printf '%s' "$dep" | sed 's#^@rpath/##')"
      for dir in "$LIB" "$PAPPL_STAGE/lib" "$PAPPL_STAGE/lib64" "$OPENSSL_PREFIX/lib" "$LIBUSB_PREFIX/lib"; do
        candidate="$dir/$name"
        if [ -f "$candidate" ]; then printf '%s\n' "$candidate"; return 0; fi
      done
      ;;
    @loader_path/*)
      name="$(printf '%s' "$dep" | sed 's#^@loader_path/##')"
      candidate="$(dirname "$owner")/$name"
      if [ -f "$candidate" ]; then printf '%s\n' "$candidate"; return 0; fi
      ;;
    @executable_path/*)
      name="$(printf '%s' "$dep" | sed 's#^@executable_path/##')"
      candidate="$BIN/$name"
      if [ -f "$candidate" ]; then printf '%s\n' "$candidate"; return 0; fi
      ;;
    /*)
      if [ -f "$dep" ]; then printf '%s\n' "$dep"; return 0; fi
      ;;
  esac
  return 1
}

PAPPL_LIB="$(find "$PAPPL_STAGE/lib" -maxdepth 1 -name 'libpappl*.dylib' -print -quit)"
if [ -z "$PAPPL_LIB" ]; then echo "Missing staged PAPPL shared library." >&2; exit 2; fi
PAPPL_RUNTIME_DEP="$(otool -L "$BIN/hp1020-printer-app" | awk '/libpappl/ { print $1; exit }')"
PAPPL_RUNTIME_NAME="$(basename "$PAPPL_RUNTIME_DEP")"
if [ -z "$PAPPL_RUNTIME_NAME" ] || [ "$PAPPL_RUNTIME_NAME" = "." ]; then
  echo "Could not determine PAPPL runtime install-name." >&2
  otool -L "$BIN/hp1020-printer-app" >&2
  exit 2
fi
cp -L "$PAPPL_LIB" "$LIB/$PAPPL_RUNTIME_NAME"

# Seed the bundle with OpenSSL runtime dylibs; recursively discover anything
# else PAPPL or OpenSSL needs below.
for dylib in "$OPENSSL_PREFIX"/lib/libssl*.dylib "$OPENSSL_PREFIX"/lib/libcrypto*.dylib; do
  [ -f "$dylib" ] || continue
  cp -L "$dylib" "$LIB/$(basename "$dylib")"
done

for pass in 1 2 3 4 5 6 7 8; do
  before="$(find "$LIB" -maxdepth 1 -name '*.dylib' -type f | wc -l | tr -d ' ')"
  while IFS= read -r owner; do
    while IFS= read -r dep; do
      [ -n "$dep" ] || continue
      is_system_dependency "$dep" && continue
      if ! source_path="$(resolve_dependency "$dep" "$owner")"; then
        echo "Unresolved third-party dependency: $dep (referenced by $owner)" >&2
        exit 2
      fi
      depbase="$(basename "$dep")"
      if [ ! -f "$LIB/$depbase" ]; then cp -L "$source_path" "$LIB/$depbase"; fi
    done < <(otool -L "$owner" | tail -n +2 | sed 's/^[[:space:]]*//' | awk '{print $1}')
  done < <(find "$LIB" -maxdepth 1 -name '*.dylib' -type f -print)
  after="$(find "$LIB" -maxdepth 1 -name '*.dylib' -type f | wc -l | tr -d ' ')"
  [ "$before" = "$after" ] && break
done

# Relink app dependencies to @rpath and dylib dependencies to @loader_path.
while IFS= read -r dep; do
  [ -n "$dep" ] || continue
  is_system_dependency "$dep" && continue
  depbase="$(basename "$dep")"
  [ -f "$LIB/$depbase" ] || { echo "Missing bundled app dependency: $dep" >&2; exit 2; }
  install_name_tool -change "$dep" "@rpath/$depbase" "$BIN/hp1020-printer-app"
done < <(otool -L "$BIN/hp1020-printer-app" | tail -n +2 | sed 's/^[[:space:]]*//' | awk '{print $1}')
# Remove build-machine/Homebrew rpaths before adding the sole package-relative app rpath.
while IFS= read -r old_rpath; do
  [ -n "$old_rpath" ] || continue
  [ "$old_rpath" = "@executable_path/../lib" ] && continue
  install_name_tool -delete_rpath "$old_rpath" "$BIN/hp1020-printer-app"
done < <(otool -l "$BIN/hp1020-printer-app" | awk '$1 == "cmd" && $2 == "LC_RPATH" { getline; getline; print $2 }')
install_name_tool -add_rpath "@executable_path/../lib" "$BIN/hp1020-printer-app" 2>/dev/null || true

for dylib in "$LIB"/*.dylib; do
  [ -f "$dylib" ] || continue
  install_name_tool -id "@rpath/$(basename "$dylib")" "$dylib"
  # Dylib dependencies are rewritten to @loader_path; remove any build-prefix rpaths.
  while IFS= read -r old_rpath; do
    [ -n "$old_rpath" ] || continue
    install_name_tool -delete_rpath "$old_rpath" "$dylib"
  done < <(otool -l "$dylib" | awk '$1 == "cmd" && $2 == "LC_RPATH" { getline; getline; print $2 }')
  # Preserve upstream @rpath load commands by resolving them against this bundle directory.
  install_name_tool -add_rpath "@loader_path" "$dylib" 2>/dev/null || true
  while IFS= read -r dep; do
    [ -n "$dep" ] || continue
    is_system_dependency "$dep" && continue
    depbase="$(basename "$dep")"
    [ -f "$LIB/$depbase" ] || { echo "Missing bundled dependency for $dylib: $dep" >&2; exit 2; }
    install_name_tool -change "$dep" "@loader_path/$depbase" "$dylib"
  done < <(otool -L "$dylib" | tail -n +2 | sed 's/^[[:space:]]*//' | awk '{print $1}')
done

# Audit all remaining load commands; no Homebrew or build-stage path may leak.
while IFS= read -r dep; do
  [ -n "$dep" ] || continue
  is_system_dependency "$dep" && continue
  case "$dep" in
    @rpath/*)
      [ -f "$LIB/$(printf '%s' "$dep" | sed 's#^@rpath/##')" ] || { echo "Broken app rpath dependency: $dep" >&2; exit 2; }
      ;;
    *) echo "Non-relocatable app dependency remains: $dep" >&2; exit 2 ;;
  esac
done < <(otool -L "$BIN/hp1020-printer-app" | tail -n +2 | sed 's/^[[:space:]]*//' | awk '{print $1}')

for dylib in "$LIB"/*.dylib; do
  [ -f "$dylib" ] || continue
  while IFS= read -r dep; do
    [ -n "$dep" ] || continue
    is_system_dependency "$dep" && continue
    case "$dep" in
      @loader_path/*)
        [ -f "$LIB/$(printf '%s' "$dep" | sed 's#^@loader_path/##')" ] || { echo "Broken dylib dependency in $dylib: $dep" >&2; exit 2; }
        ;;
      @rpath/*)
        [ -f "$LIB/$(printf '%s' "$dep" | sed 's#^@rpath/##')" ] || { echo "Broken @rpath dylib dependency in $dylib: $dep" >&2; exit 2; }
        otool -l "$dylib" | grep -A2 'cmd LC_RPATH' | grep -Fq '@loader_path' || { echo "Missing @loader_path rpath in $dylib for $dep" >&2; exit 2; }
        ;;
      *) echo "Non-relocatable dylib dependency in $dylib: $dep" >&2; exit 2 ;;
    esac
  done < <(otool -L "$dylib" | tail -n +2 | sed 's/^[[:space:]]*//' | awk '{print $1}')
done

# install_name_tool invalidates Mach-O signatures; sign after all load-command edits.
for dylib in "$LIB"/*.dylib; do
  [ -f "$dylib" ] || continue
  codesign --force --sign - --timestamp=none "$dylib"
  codesign --verify --strict --verbose=2 "$dylib"
done
codesign --force --sign - --timestamp=none "$BIN/hp1020-printer-app"
codesign --verify --strict --verbose=2 "$BIN/hp1020-printer-app"
