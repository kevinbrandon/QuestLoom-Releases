#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

if [ -n "${LUA_BIN:-}" ]; then
    set -- "$LUA_BIN"
    if [ -n "${LUA_ARG:-}" ]; then set -- "$@" "$LUA_ARG"; fi
elif command -v lua5.1 >/dev/null 2>&1; then
    set -- lua5.1
elif command -v luajit >/dev/null 2>&1; then
    set -- luajit
elif command -v texluajit >/dev/null 2>&1; then
    set -- texluajit --luaonly
else
    printf '%s\n' 'Install Lua 5.1 or LuaJIT, or set LUA_BIN to a compatible interpreter.' >&2
    exit 1
fi

for test_file in tests/*.lua; do
    printf '\n%s\n' "$test_file"
    "$@" "$test_file"
done
