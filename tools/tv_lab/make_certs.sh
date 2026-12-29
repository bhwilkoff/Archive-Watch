#!/usr/bin/env bash
# A certificate for archive.org that only the lab's own build of the app trusts (add_probe.py). Made with that build.
set -euo pipefail
out=$1; mkdir -p "$out"; cd "$out"
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -keyout ca.key -out ca.pem -subj "/CN=TV lab" \
  -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign,cRLSign 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout site.key -out site.csr -subj "/CN=archive.org" 2>/dev/null
printf 'subjectAltName=DNS:archive.org,DNS:*.archive.org,DNS:*.us.archive.org\nextendedKeyUsage=serverAuth\n' > ext
openssl x509 -req -in site.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -extfile ext -out site.pem 2>/dev/null
cat ca.pem >> site.pem
rm ca.key site.csr ext
