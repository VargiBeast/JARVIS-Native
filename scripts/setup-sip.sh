#!/bin/bash
# Build official open-source PJSIP Python binding in a dedicated local venv.
# No SIP credentials are requested or written by this installer.
set -euo pipefail
version=2.17
venv="${JARVIS_SIP_VENV:-$HOME/.local/share/jarvis-sip/venv}"
python="${JARVIS_SIP_PYTHON:-python3}"
if [[ "$(uname -s)" == Darwin ]] && command -v brew >/dev/null && [[ -z "${JARVIS_SIP_PYTHON:-}" ]]; then
  python="$(brew --prefix python@3.12)/bin/python3.12"
fi
command -v swig >/dev/null || { echo "Install SWIG first (brew install swig)."; exit 1; }
command -v "$python" >/dev/null || { echo "Install Python 3.12 first (brew install python@3.12)."; exit 1; }
command -v git >/dev/null
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$(dirname "$venv")"
"$python" -m venv "$venv"
"$venv/bin/python" -m pip install --upgrade 'setuptools<81' wheel
git clone --depth 1 --branch "$version" https://github.com/pjsip/pjproject.git "$work/pjproject"
cd "$work/pjproject"
args=(--disable-video --disable-sound)
if [[ "$(uname -s)" == Darwin ]] && command -v brew >/dev/null; then
    args+=("--with-ssl=$(brew --prefix openssl@3)")
fi
./configure "${args[@]}" CFLAGS="-fPIC -O2" CXXFLAGS="-fPIC -O2"
make dep
make -j "${JARVIS_SIP_JOBS:-4}"
cd pjsip-apps/src/swig/python
make wheel "PYTHON_EXE=$venv/bin/python"
"$venv/bin/python" -m pip install --force-reinstall dist/*.whl
"$venv/bin/python" -I -c 'import pjsua2 as p; print("PJSIP binding ready")'
printf 'SIP Python executable: %s/bin/python\n' "$venv"
