#!/bin/sh
# Runs the protocol and drip compensation tests on this computer, no board needed.
set -e
cd "$(dirname "$0")"
c++ -std=c++17 -Wall -Wextra -O1 tests.cpp -o run_tests
./run_tests
