#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
mkdir -p Build
python3 Scripts/build_dictionary.py Build
clang++ -O2 -std=c++17 -Wall -Wextra -c Engine/Quick.cpp -o Build/Quick.o
clang++ -O2 -std=c++17 -Wall -Wextra Build/Quick.o Tests/engine.cpp -o Build/engine-tests
clang++ -O2 -std=c++17 -Wall -Wextra Build/Quick.o Tests/inspect.cpp -o Build/inspect
Build/engine-tests "$@"
