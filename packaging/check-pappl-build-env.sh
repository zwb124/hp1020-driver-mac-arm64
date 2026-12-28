#!/bin/bash
set -u

echo "== Host =="
sw_vers
uname -m

echo
echo "== Apple developer tools =="
if xcrun --find clang >/dev/null 2>&1; then
  xcrun --find clang
  clang --version | head -n 1
else
  echo "clang: MISSING"
fi
if command -v make >/dev/null 2>&1; then make --version | head -n 1; else echo "make: MISSING"; fi

echo
echo "== CUPS =="
if [ -x /usr/bin/cups-config ]; then
  /usr/bin/cups-config --version
  /usr/bin/cups-config --cflags
  /usr/bin/cups-config --libs
else
  echo "cups-config: MISSING"
fi

echo
echo "== pkg-config =="
if command -v pkg-config >/dev/null 2>&1; then
  pkg-config --version
else
  echo "pkg-config: MISSING"
fi

echo
echo "== Homebrew =="
if command -v brew >/dev/null 2>&1; then
  brew --prefix
  for formula in pkgconf openssl@3; do
    if brew list --versions "$formula" >/dev/null 2>&1; then
      brew list --versions "$formula"
    else
      echo "$formula: not installed"
    fi
  done
else
  echo "Homebrew: not installed"
fi

echo
echo "== PAPPL =="
if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists pappl2; then
  echo "PAPPL $(pkg-config --modversion pappl2) already available"
elif command -v pkg-config >/dev/null 2>&1 && pkg-config --exists pappl; then
  echo "PAPPL $(pkg-config --modversion pappl) already available"
else
  echo "PAPPL development package: not found (expected before the framework build)"
fi

echo
echo "Diagnostic only: this script does not install, modify, or remove anything."
