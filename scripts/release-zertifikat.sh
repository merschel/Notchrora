#!/bin/sh
# Erzeugt einmalig das Zertifikat, mit dem GitHub die Releases signiert. Aufruf: scripts/release-zertifikat.sh <neuer Ordner>
# Es kommt nicht in den Schlüsselbund und nicht ins Repo. Was mit den Dateien zu tun ist, steht in docs/release.md.
set -e
ziel="${1:-}"
[ -n "$ziel" ] || { echo "Aufruf: scripts/release-zertifikat.sh <neuer Ordner>" >&2; exit 2; }
[ ! -e "$ziel" ] || { echo "$ziel gibt es schon. Ein neues Zertifikat würde bei allen Nutzern die Freigaben zurücksetzen." >&2; exit 1; }
umask 077
mkdir -p "$ziel"; ziel=$(cd "$ziel" && pwd -P)
if git -C "$ziel" rev-parse --show-toplevel >/dev/null 2>&1; then
    rmdir "$ziel"; echo "Der Ordner liegt in einem Git-Repo. Bitte einen außerhalb nehmen." >&2; exit 1
fi
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/cfg" <<'CFG'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=Notchbeacon Dev
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CFG
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -days 7300 -config "$tmp/cfg" 2>/dev/null
uuidgen | tr -d '\n' > "$ziel/RELEASE_P12_PASSWORD"
/usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "Notchbeacon Dev" -out "$tmp/release.p12" -passout "file:$ziel/RELEASE_P12_PASSWORD"
base64 -i "$tmp/release.p12" | tr -d '\n' > "$ziel/RELEASE_P12"
echo "Fertig. In $ziel liegen zwei Dateien, jede heißt wie das Secret, in das ihr Inhalt gehört:"
echo "  RELEASE_P12"
echo "  RELEASE_P12_PASSWORD"
