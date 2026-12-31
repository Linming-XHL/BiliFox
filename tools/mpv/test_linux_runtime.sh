#!/usr/bin/env bash
# Real ELF fixtures, no root access, no system-wide library modifications.
set -euo pipefail

cd "$(dirname "$0")/../.."
if [[ $# -gt 0 ]]; then
  renderer=$1
else
  renderer=$(python3 - <<'PY'
import json
from pathlib import Path
from urllib.parse import urljoin, urlparse, unquote
config = Path(".dart_tool/package_config.json").resolve()
entry = next(p for p in json.loads(config.read_text())["packages"] if p["name"] == "media_kit_video")
print(Path(unquote(urlparse(urljoin(config.as_uri(), entry["rootUri"])).path)) / "linux")
PY
)
fi
test -f "$renderer/mpv_runtime.cc"
test -f "$renderer/include/media_kit_video/mpv_runtime.h"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/installed" "$tmp/standard" "$tmp/link"
cat > "$tmp/fake.c" <<'C'
#ifndef API_MAJOR
#define API_MAJOR 2
#endif
unsigned long mpv_client_api_version(void) { return (API_MAJOR << 16) | 6; }
#define MPV_STUB(name) void name(void) {}
MPV_STUB(mpv_create)
MPV_STUB(mpv_initialize)
MPV_STUB(mpv_terminate_destroy)
MPV_STUB(mpv_wait_event)
MPV_STUB(mpv_set_wakeup_callback)
MPV_STUB(mpv_get_property)
MPV_STUB(mpv_free_node_contents)
MPV_STUB(mpv_set_option_string)
MPV_STUB(mpv_render_context_create)
MPV_STUB(mpv_render_context_free)
MPV_STUB(mpv_render_context_render)
MPV_STUB(mpv_render_context_set_update_callback)
#ifndef MISSING_API
MPV_STUB(mpv_render_context_update)
#endif
C
# Unique SONAME models an ABI-compatible filename only present at its full
# versioned name. A link-time DT_NEEDED for that SONAME cannot be satisfied.
gcc -shared -fPIC "$tmp/fake.c" -Wl,-soname,libmpv.so.234567 -o "$tmp/installed/libmpv.so.2.9.0"
gcc -shared -fPIC "$tmp/fake.c" -DAPI_MAJOR=99 -Wl,-soname,libmpv.so.99 -o "$tmp/installed/libmpv.so.99.0"
gcc -shared -fPIC "$tmp/fake.c" -DMISSING_API -Wl,-soname,libmpv.so.2.10 -o "$tmp/installed/libmpv.so.2.10.0"
gcc -shared -fPIC "$tmp/fake.c" -Wl,-soname,libmpv-custom.so -o "$tmp/installed/libmpv-custom.so"
ln -s "$tmp/installed/libmpv.so.2.9.0" "$tmp/link/libmpv.so"
ln -s "$tmp/installed/libmpv.so.2.9.0" "$tmp/standard/libmpv.so.2"

cat > "$tmp/linked.c" <<'C'
extern unsigned long mpv_client_api_version(void);
int main(void) { return mpv_client_api_version() >> 16 != 2; }
C
gcc "$tmp/linked.c" -L"$tmp/link" -lmpv -o "$tmp/hard-linked"
readelf -d "$tmp/hard-linked" | grep -F 'libmpv.so.234567'
if LD_LIBRARY_PATH="$tmp/installed" "$tmp/hard-linked" > "$tmp/old.log" 2>&1; then
  echo 'Expected hard-coded SONAME loader failure' >&2
  exit 1
fi
grep -F 'libmpv.so.234567' "$tmp/old.log"

for mode in fallback override cache reject; do
  dart tools/mpv/test_linux_mpv_library.dart "$mode" "$tmp/installed"
done
LD_LIBRARY_PATH="$tmp/standard" dart tools/mpv/test_linux_mpv_library.dart standard "$tmp/installed"

cat > "$tmp/native.cc" <<'CPP'
#include "mpv_runtime.h"
#include <dlfcn.h>
#include <cassert>
#include <cstdio>
#include <string>

int main(int argc, char** argv) {
  assert(argc == 4);
  void* first = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  void* second = dlopen(argv[2], RTLD_NOW | RTLD_LOCAL);
  void* incomplete = dlopen(argv[3], RTLD_NOW | RTLD_LOCAL);
  assert(first && second && incomplete);
  const auto address = reinterpret_cast<std::uintptr_t>(
      dlsym(first, "mpv_client_api_version"));
  const auto mismatch = reinterpret_cast<std::uintptr_t>(
      dlsym(second, "mpv_client_api_version"));
  const auto missing = reinterpret_cast<std::uintptr_t>(
      dlsym(incomplete, "mpv_client_api_version"));
  assert(address && mismatch && missing && address != mismatch);
  std::string error;
  assert(!bilifox_mpv::initialize(argv[1], mismatch, error));
  assert(!bilifox_mpv::initialize(argv[3], missing, error));
  assert(error.find("mpv_render_context_update") != std::string::npos);
  assert(bilifox_mpv::initialize(argv[1], address, error));
  assert(reinterpret_cast<void*>(bilifox_mpv::api.render_context_update) ==
      dlsym(first, "mpv_render_context_update"));
  assert(bilifox_mpv::initialize(argv[1], address, error));
  assert(!bilifox_mpv::initialize(argv[2], mismatch, error));
  dlclose(first);
  dlclose(second);
  dlclose(incomplete);
  assert(bilifox_mpv::api.render_context_update);
  std::puts("PASS: native renderer uses the identical loaded libmpv; missing or mismatching symbols fail safely");
}
CPP
if [[ -n "${MPV_TEST_INCLUDE_DIR:-}" ]]; then
  flags=(-I"$MPV_TEST_INCLUDE_DIR")
else
  read -r -a flags <<< "$(pkg-config --cflags mpv)"
fi
g++ -std=c++17 -Wall -Wextra -Werror "${flags[@]}" \
  -I"$renderer/include/media_kit_video" \
  "$renderer/mpv_runtime.cc" "$tmp/native.cc" -ldl -o "$tmp/runtime"
if readelf -d "$tmp/runtime" | grep -E 'NEEDED.*libmpv\.so'; then
  echo 'Runtime binding still links a fixed libmpv SONAME' >&2
  exit 1
fi
"$tmp/runtime" "$tmp/installed/libmpv.so.2.9.0" "$tmp/installed/libmpv-custom.so" "$tmp/installed/libmpv.so.2.10.0"
