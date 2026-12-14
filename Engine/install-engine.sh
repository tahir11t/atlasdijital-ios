#!/bin/bash
# Xcode build step: puts Python, yt-dlp and the engine script inside the app.
set -e
# Builds made without an Apple identity get a local signature; the install tool signs everything again.
export EXPANDED_CODE_SIGN_IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:--}"
mkdir -p "$CODESIGNING_FOLDER_PATH/packages"
rsync -a --delete "$PROJECT_DIR/Engine/Support/packages/" "$CODESIGNING_FOLDER_PATH/packages/"
cp "$PROJECT_DIR/Engine/atlas_engine.py" "$CODESIGNING_FOLDER_PATH/packages/"
source "$PROJECT_DIR/Engine/Support/Python.xcframework/build/utils.sh"
install_python Engine/Support/Python.xcframework
install_site_packages Engine/Support/Python.xcframework packages
