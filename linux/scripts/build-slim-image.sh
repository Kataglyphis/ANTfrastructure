#!/usr/bin/env bash
# The slim add-on under the name the chain and docs/slim-image.md#how-it-is-built still use: build-addon-image.sh --addon slim
exec "$(dirname "${BASH_SOURCE[0]}")/build-addon-image.sh" --addon slim "$@"
