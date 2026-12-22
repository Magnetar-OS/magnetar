#!/usr/bin/env bash
#
# Publish built distribution packages to [magnetar]: stage them into a copy of
# the R2 bucket that serves it, sign, check the result the way a user's pacman
# would, and upload.
# The publish job of .github/workflows/packages.yml runs this; it is a script
# so that tests/publish-packages.sh can run all of it against a throwaway
# bucket and key.
#
#   tools/publish-packages.sh <dir of built *.pkg.tar.zst>
#
# Environment:
#   R2_BUCKET              the bucket behind repo.magnetaros.com (required)
#   AWS_ENDPOINT_URL, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY
#                          the account's R2 endpoint and a key for the bucket
#   LINUX_GPG_KEY_ID       signing key; default: the first secret key in the keyring
#   LINUX_GPG_PASSPHRASE   its passphrase
#
# Adds every built package whose exact filename is not already in [magnetar].
# A version is published once: to ship a change, bump pkgver or pkgrel.
# Rebuilding an unchanged PKGBUILD therefore publishes nothing, which is what
# makes the nightly run safe — and a configuration package whose contents
# changed without a bump fails the run instead of publishing nothing.
#
# It also finishes renames. A package that another package in the repository
# replaces (tools/repo-superseded.sh) is removed from the database and the
# tree, in both architectures: the app pipelines publish the new name and
# never touch the old one, which would otherwise stay installable for good.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$root/branding.env"

DIST="$(cd "${1:?usage: publish-packages.sh <dir of built packages>}" && pwd)"
BUCKET="${R2_BUCKET:?R2_BUCKET is not set}"
: "${AWS_ENDPOINT_URL:?AWS_ENDPOINT_URL is not set}"
export AWS_DEFAULT_REGION=auto
REPO="$DISTRO_REPO_NAME"
KEY="${LINUX_GPG_KEY_ID:-$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/ {print $10; exit}')}"
[[ -n $KEY ]] || { echo "::error::No signing key: set LINUX_GPG_KEY_ID or import the secret key first."; exit 1; }
WORK="$(mktemp -d)"; trap 'unlock; rm -rf "$WORK"' EXIT
STAGE="$WORK/stage"

# One publisher at a time. The app pipelines (linux-release-kit's
# arch-repo.yml) write the same databases and take the same lock: an object
# only one of them can create. One left by a killed job is taken over after 30
# minutes, by a write that only succeeds on the lock that was read.
LOCK=.publish-lock
LOCKED=0
put_lock() {
  printf '%s\n' "publish-packages.sh ${GITHUB_RUN_ID:-$HOSTNAME.$$}" > "$WORK/lock"
  if aws s3api put-object --bucket "$BUCKET" --key "$LOCK" --body "$WORK/lock" "$@" >/dev/null 2>"$WORK/lock.err"; then
    LOCKED=1; return 0
  fi
  grep -qE 'PreconditionFailed|ConditionalRequestConflict|\(412\)|\(409\)' "$WORK/lock.err" && return 1
  echo "::error::Cannot write to the R2 bucket $BUCKET: $(tr '\n' ' ' < "$WORK/lock.err")"
  exit 1
}
unlock() {
  (( LOCKED )) || return 0
  aws s3api delete-object --bucket "$BUCKET" --key "$LOCK" >/dev/null \
    || echo "::warning::Could not remove $LOCK from $BUCKET; the next publisher takes it over after 30 minutes."
  LOCKED=0
}
lock() {
  local etag modified
  for _ in $(seq 1 120); do
    put_lock --if-none-match '*' && return 0
    if read -r etag modified < <(aws s3api head-object --bucket "$BUCKET" --key "$LOCK" \
         --query '[ETag,LastModified]' --output text 2>/dev/null) \
       && (( $(date +%s) - $(date -d "$modified" +%s) > 1800 )); then
      echo "::warning::Taking over a publish lock left at $modified"
      put_lock --if-match "$etag" && return 0
    fi
    sleep $(( 10 + RANDOM % 10 ))
  done
  echo "::error::Another publisher has held $LOCK in $BUCKET for the whole wait"
  exit 1
}

sign() { gpg --batch --yes -u "$KEY" --passphrase "${LINUX_GPG_PASSPHRASE:-}" --detach-sign --output "$1.sig" "$1"; }

# A package file's name without version, release and architecture.
pkgname_of() { printf '%s' "$1" | sed -E 's/-[^-]+-[^-]+-[^-]+\.pkg\.tar\.zst$//'; }

# A package file's version-release.
version_of() { local base="${1%-*.pkg.tar.zst}"; printf '%s' "${base#"$(pkgname_of "$1")"-}"; }

# The files of package $1 in the current directory. The [0-9] guard keeps
# magnetar-repos-* from matching another package's files.
files_of() {
  find . -maxdepth 1 -type f -printf '%f\n' \
    | grep -E "^$1-[0-9][^-]*-[0-9]+-(any|x86_64|aarch64)\.pkg\.tar\.zst$" || true
}

# Every file a package installs, with its content hash. Metadata (.PKGINFO's
# build date, .MTREE, .BUILDINFO) differs on every build.
payload() {
  local d; d="$(mktemp -d)"
  bsdtar -xf "$1" -C "$d" --exclude '.PKGINFO' --exclude '.MTREE' --exclude '.BUILDINFO'
  ( cd "$d" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum )
  rm -rf "$d"
}

# The database in the current directory as the files the bucket serves — real
# files, not repo-add's symlinks (it links the signatures too) — each signed.
finish_db() {
  # repo-add and repo-remove keep the previous database as *.old and rename
  # its signature to *.old.sig; neither belongs in the published tree.
  rm -f "$REPO.db" "$REPO.files" "$REPO.db.sig" "$REPO.files.sig" ./*.old ./*.old.sig
  cp "$REPO.db.tar.gz" "$REPO.db"
  cp "$REPO.files.tar.gz" "$REPO.files"
  local db
  for db in "$REPO.db" "$REPO.db.tar.gz" "$REPO.files" "$REPO.files.tar.gz"; do sign "$db"; done
}

# Distro packages are x86_64 or `any`; the distribution is x86_64 only, so
# they go in x86_64/ alone.
stage() {
  local pkg f name old dir p sig n superseded gone newer
  mkdir -p "$STAGE"
  aws s3 cp "s3://$BUCKET" "$STAGE" --recursive --only-show-errors --exclude "$LOCK"
  cd "$STAGE/x86_64"
  ADDED=(); REMOVED=(); CHANGED=()
  for pkg in "$DIST"/*.pkg.tar.zst; do
    [[ -e $pkg ]] || continue
    f="$(basename "$pkg")"
    if [ -e "$f" ]; then
      # Already published. For the configuration packages (`any`, nothing
      # compiled, so a rebuild is byte-for-byte the same payload) a difference
      # means the PKGBUILD's files changed without a pkgrel bump, and this run
      # would silently ship nothing. cutecosmic compiles and is not
      # reproducible.
      case "$f" in
        *-any.pkg.tar.zst)
          if [ "$(payload "$pkg")" != "$(payload "$f")" ]; then
            echo "::error::$f is already published with different contents. Bump pkgrel in pkgbuilds/$(pkgname_of "$f")/PKGBUILD to ship the change."
            exit 1
          fi ;;
      esac
      continue
    fi
    # Nothing superseded is kept (below), so an older build than the one
    # published would replace it in the database: never publish backwards.
    newer="$(files_of "$(pkgname_of "$f")" | while read -r p; do
      [ "$(vercmp "$(version_of "$p")" "$(version_of "$f")")" -le 0 ] || echo "$p"
    done)"
    if [ -n "$newer" ]; then
      echo "Skipping $f: [magnetar] already has the newer $newer"
      continue
    fi
    cp "$pkg" .
    sign "$f"
    ADDED+=("$f")
    # Keep one superseded version, as the app pipelines do (keep: '1'): a
    # machine whose database is a little old still finds the file it names.
    name="$(pkgname_of "$f")"
    # (`|| true`: grep exits 1 when this is the package's only version.)
    files_of "$name" | grep -vx "$f" | sort -V | head -n -1 | while read -r old; do
      echo "Pruning superseded $old"; rm -f "$old" "$old.sig"
    done || true
  done
  cd "$STAGE"

  if [ "${#ADDED[@]}" -gt 0 ]; then
    # [magnetar] is SigLevel = Required: an unsigned package in it is one
    # nobody can install, and a signature without its file verifies nothing.
    # Both architectures, since the app pipelines write aarch64/ too.
    for dir in x86_64 aarch64; do
      [ -d "$dir" ] || continue
      find "$dir" -maxdepth 1 -type f -name '*.pkg.tar.zst' | while read -r p; do
        [ -e "$p.sig" ] || { echo "Removing unsigned $p"; rm -f "$p"; }
      done
      find "$dir" -maxdepth 1 -type f -name '*.sig' | while read -r sig; do
        [ -e "${sig%.sig}" ] || { echo "Removing orphan signature $sig"; rm -f "$sig"; }
      done
    done

    # repo-add appends to the EXISTING database, so the apps' entries survive.
    ( cd x86_64
      rm -f "$REPO.db" "$REPO.files"
      repo-add -q "$REPO.db.tar.gz" "${ADDED[@]}" )
    CHANGED+=(x86_64)
  fi

  # Finish renames: drop every package that another one in the database
  # replaces, with its files. After the additions, so a rename published by
  # this very run is finished by it too.
  for dir in x86_64 aarch64; do
    [ -f "$dir/$REPO.db.tar.gz" ] || continue
    superseded="$("$root/tools/repo-superseded.sh" "$dir/$REPO.db.tar.gz")"
    [ -n "$superseded" ] || continue
    mapfile -t gone <<< "$superseded"
    ( cd "$dir"
      rm -f "$REPO.db" "$REPO.files"
      repo-remove -q "$REPO.db.tar.gz" "${gone[@]}"
      for n in "${gone[@]}"; do
        files_of "$n" | while read -r old; do
          echo "Removing $dir/$old: $n is replaced by another package in [$REPO]"; rm -f "$old" "$old.sig"
        done
      done )
    for n in "${gone[@]}"; do REMOVED+=("$n"); done
    [[ " ${CHANGED[*]} " == *" $dir "* ]] || CHANGED+=("$dir")
  done

  for dir in "${CHANGED[@]}"; do ( cd "$dir" && finish_db ); done
}

# What a user's machine does: trust only the published key, require
# signatures on packages and database, sync every database this run changed,
# and fetch every package just added.
validate() {
  local v dir f names=()
  v="$(mktemp -d -p "$WORK")"
  mkdir -p "$v/gnupg"
  pacman-key --gpgdir "$v/gnupg" --init >/dev/null
  pacman-key --gpgdir "$v/gnupg" --add "$STAGE/$REPO.asc" >/dev/null
  pacman-key --gpgdir "$v/gnupg" --lsign-key "$KEY" >/dev/null
  for dir in "${CHANGED[@]}"; do
    mkdir -p "$v/$dir/db" "$v/$dir/cache"
    printf '[options]\nArchitecture = %s\n[%s]\nSigLevel = Required DatabaseRequired\nServer = file://%s/%s\n' \
      "$dir" "$REPO" "$STAGE" "$dir" > "$v/$dir/pacman.conf"
    pacman --config "$v/$dir/pacman.conf" --dbpath "$v/$dir/db" --cachedir "$v/$dir/cache" \
      --gpgdir "$v/gnupg" --noconfirm -Sy
  done
  [ "${#ADDED[@]}" -gt 0 ] || return 0
  for f in "${ADDED[@]}"; do names+=("$(pkgname_of "$f")"); done
  pacman --config "$v/x86_64/pacman.conf" --dbpath "$v/x86_64/db" --cachedir "$v/x86_64/cache" \
    --gpgdir "$v/gnupg" --noconfirm -Sw --nodeps --nodeps "${names[@]}"
}

message() {
  local parts=() removed
  if [ "${#ADDED[@]}" -gt 0 ]; then
    parts+=("$(printf '%s\n' "${ADDED[@]}" | sed -E 's/-([^-]+-[^-]+)-[^-]+\.pkg\.tar\.zst$/ \1/' | paste -sd, - | sed 's/,/, /g') (x86_64)")
  fi
  if [ "${#REMOVED[@]}" -gt 0 ]; then
    removed="$(printf '%s\n' "${REMOVED[@]}" | sort -u | paste -sd, - | sed 's/,/, /g')"
    parts+=("$removed removed: replaced by another package")
  fi
  local IFS=';'; printf '%s' "${parts[*]}" | sed 's/;/; /g'
}

# Every key in the bucket but the lock, sorted here. R2 does not list keys in
# byte order, and `aws s3 sync` walks both sides as if they were: with
# --delete it removed files that were on both, live ones included. So nothing
# below syncs; it copies and deletes what comparing two sorted lists names.
keys() {
  local out
  out="$(aws s3api list-objects-v2 --bucket "$BUCKET" --query 'Contents[].[Key]' --output text)" || return 1
  { grep -vxF -e "$LOCK" -e None <<< "$out" || true; } | LC_ALL=C sort
}

# Packages first, the databases that name them next, removals last, so no
# reader is sent to a file that is not there. A package's filename carries its
# version and its content never changes.
upload() {
  local key
  keys > "$WORK/remote"
  ( cd "$STAGE" && find -L . -type f -printf '%P\n' ) | LC_ALL=C sort > "$WORK/local"
  while read -r key; do
    case "$key" in *.pkg.tar.zst|*.pkg.tar.zst.sig) ;; *) continue ;; esac
    aws s3 cp "$STAGE/$key" "s3://$BUCKET/$key" --only-show-errors \
      --cache-control 'public, max-age=31536000, immutable'
  done < <(LC_ALL=C comm -13 "$WORK/remote" "$WORK/local")
  aws s3 cp "$STAGE" "s3://$BUCKET" --recursive --only-show-errors \
    --exclude '*.pkg.tar.zst' --exclude '*.pkg.tar.zst.sig' \
    --cache-control 'no-cache'
  while read -r key; do
    aws s3 rm "s3://$BUCKET/$key" --only-show-errors
  done < <(LC_ALL=C comm -23 "$WORK/remote" "$WORK/local")
  keys > "$WORK/remote"
  if ! diff "$WORK/local" "$WORK/remote" > "$WORK/differs"; then
    echo "::error::The bucket $BUCKET does not hold what was published (< staged, > in the bucket):"
    cat "$WORK/differs"
    exit 1
  fi
}

lock
stage
if [ "${#CHANGED[@]}" -eq 0 ]; then
  echo "Every built version is already in [$REPO], and nothing in it is replaced; nothing to publish."
  exit 0
fi
validate
upload
echo "Published: $(message)"
