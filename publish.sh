#!/bin/bash
set -eu
cd "$(dirname "$0")"
python=build/cos-env/bin/python
if [[ ! -x $python ]]; then python3 -m venv build/cos-env; fi
if ! "$python" -c 'import qcloud_cos' 2>/dev/null; then
  "$python" -m pip install cos-python-sdk-v5==1.9.47
fi
exec "$python" release/publish.py "$@"
