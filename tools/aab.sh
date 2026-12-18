#!/bin/sh
# aab.sh KEY.pem CERT.der: Jamra as an Android App Bundle for Google Play, signed with your
# upload key (keep it: Play takes updates only from the same key).
#   openssl genrsa -out upload-key.pem 4096
#   openssl req -new -x509 -key upload-key.pem -out upload-cert.pem -days 10000 -subj "/CN=Sultan Al Isaiee"
#   openssl x509 -in upload-cert.pem -outform DER -out upload-cert.der
[ $# -ge 2 ] || { echo "usage: sh tools/aab.sh KEY.pem CERT.der"; exit 2; }
here="$(cd "$(dirname "$0")/.." && pwd)"
key="$1"; cert="$2"; shift 2
cd "$here" && sh tools/apk.sh --aab --key:"$key" --cert:"$cert" -o:jamra.aab "$@"
