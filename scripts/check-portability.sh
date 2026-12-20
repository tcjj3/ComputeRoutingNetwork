#!/bin/sh
set -eu

cargo check \
  -p crn-types \
  -p crn-boot-abi \
  -p crn-core \
  -p crn-resources \
  -p crn-planner \
  -p crn-runtime-core

cargo test --workspace
