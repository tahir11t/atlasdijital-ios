#!/bin/bash
# Fetches Python for iPhone and yt-dlp into Engine/Support. Every file is checked against a fixed fingerprint.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf Support && mkdir -p Support/packages && cd Support

get() { # address, sha256, file
  curl -fsSL --retry 3 "$1" -o "$3"
  echo "$2  $3" | shasum -a 256 -c -
}

get "https://github.com/beeware/Python-Apple-support/releases/download/3.14-b15/Python-3.14-iOS-support.b15.tar.gz" \
    543c275cf92687e6a89d11e30ffe864ce2cddfd66329103d692dc7aec2fb1a47 python.tar.gz
tar -xzf python.tar.gz && rm python.tar.gz

cat > requirements.txt <<'END'
yt-dlp==2026.12.12 --hash=sha256:76b13e5485f34841bf10807be1103bb9d8e0551c0aef9aedbfd0e8eb69d9d974
yt-dlp-ejs==0.9.0 --hash=sha256:26645e3c6ef8cf9fe1ecd99fbbc56c4e2571ee00d0e405bf042b8ceeed55659b
certifi==2026.11.20 --hash=sha256:7422df25243767b9877031a2248cb14d09ddac9beee846f4cef3d5c9191d488f
END
python3 -m pip download --quiet --no-deps --only-binary :all: --python-version 3.14 --require-hashes -r requirements.txt -d wheels
for w in wheels/*.whl; do unzip -qo "$w" -d packages; done
rm -rf wheels packages/*.data
ls; ls packages
