#!/usr/bin/env bash
#
# Publish an ISO that has been installed and booted: check it, sign its
# checksum and upload both to the bucket behind https://iso.magnetaros.com.
#
#   tools/publish-iso.sh <dir with one *.iso and its SHA256SUMS>
#
# By hand, not from CI: iso.yml builds an ISO after every push, and only one
# somebody has installed from should be offered for download.
#
# The bucket is not the packages' one. Both package publishers copy that whole
# bucket on every run.
#
# Environment:
#   R2_ISO_BUCKET               default: magnetar-iso
#   AWS_ENDPOINT_URL, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY
#                               the account's R2 endpoint and a key for the bucket
#   MAGNETAR_SIGNING_PASSPHRASE from ~/.config/magnetar/secrets.env
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$root/branding.env"
dir="$(cd "${1:?usage: publish-iso.sh <dir with one *.iso and its SHA256SUMS>}" && pwd)"
bucket="${R2_ISO_BUCKET:-magnetar-iso}"
: "${AWS_ENDPOINT_URL:?AWS_ENDPOINT_URL is not set}" "${MAGNETAR_SIGNING_PASSPHRASE:?MAGNETAR_SIGNING_PASSPHRASE is not set}"
export AWS_DEFAULT_REGION=auto
fpr=382D984841F8C8A2BFB952675623FAF3DF36FFAF

shopt -s nullglob
isos=("$dir"/*.iso)
[[ ${#isos[@]} -eq 1 ]] || { echo "publish-iso: $dir has ${#isos[@]} ISOs, expected one" >&2; exit 2; }
( cd "$dir" && sha256sum --check --strict SHA256SUMS )

# buildiso names it <distro>-<profile>-linux-<yymmdd>.iso
date="$(sed -nE 's/.*-([0-9]{6})\.iso$/\1/p' <<<"${isos[0]}")"
[[ -n $date ]] || { echo "publish-iso: no build date in $(basename "${isos[0]}")" >&2; exit 2; }
name="$DISTRO_ID-$date-x86_64.iso"

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
awk -v n="$name" '{print $1 "  " n}' "$dir/SHA256SUMS" > "$work/$name.sha256"
gpg --batch --yes --pinentry-mode loopback --passphrase-fd 0 --local-user "$fpr" --armor \
  --detach-sign --output "$work/$name.sha256.asc" "$work/$name.sha256" <<<"$MAGNETAR_SIGNING_PASSPHRASE"
gpg --verify "$work/$name.sha256.asc" "$work/$name.sha256"

# The ISO first: a checksum must never be up without the file it describes.
aws s3 cp "${isos[0]}" "s3://$bucket/$name" --only-show-errors --content-type application/x-iso9660-image
aws s3 cp "$work/$name.sha256" "s3://$bucket/$name.sha256" --only-show-errors --content-type text/plain
aws s3 cp "$work/$name.sha256.asc" "s3://$bucket/$name.sha256.asc" --only-show-errors --content-type text/plain

want="$(stat -c %s "${isos[0]}")"
got="$(curl -fsSI "https://iso.magnetaros.com/$name" | tr -d '\r' | awk 'tolower($1)=="content-length:" {print $2}')"
[[ $got == "$want" ]] || { echo "publish-iso: https://iso.magnetaros.com/$name serves ${got:-nothing}, expected $want bytes" >&2; exit 1; }
echo "https://iso.magnetaros.com/$name"
