#!/usr/bin/env bash
# Index local packages and, in Pages CI, the latest stable VE release.
# Publish only the validated staging directory. Never commit release binaries.
set -euo pipefail

repository_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${repository_root:?}"

for command_name in apt-ftparchive xz; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "Missing required command: $command_name" >&2
    exit 69
  fi
done

name="${REPOSITORY_NAME:-$(basename "$repository_root")}"
owner="${REPOSITORY_OWNER:-$name}"
work_dir="$(mktemp -d "$repository_root/.repo-build.XXXXXX")"
trap 'rm -rf -- "${work_dir:?}"' EXIT
site_dir="$work_dir/site"
mkdir -p "$site_dir"

shopt -s nullglob
packages=(debs/*.deb)
shopt -u nullglob

# Running from the root keeps each Filename relative: debs/<file>.deb.
if ((${#packages[@]} > 0)); then
  apt-ftparchive packages debs > "$work_dir/Packages"
else
  : > "$work_dir/Packages"
fi

# Use only the two immutable-by-version filenames from the stable release.
# Stage on the runner, not in the checked-out debs/ or the git history.
if [[ ${SYNC_VE_RELEASE:-0} == 1 ]]; then
  : "${GITHUB_REPOSITORY:?}"
  tag=$(gh api "repos/$GITHUB_REPOSITORY/releases/latest" --jq '.tag_name')
  if [[ ! $tag =~ ^v([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
    echo "::error::Expected a stable vX.Y.Z release" >&2
    exit 1
  fi
  version=${BASH_REMATCH[1]}
  package=codes.wingchan.ve-enhanced
  echo "Indexing $package $tag from $GITHUB_REPOSITORY"
  (
    cd "${site_dir:?}"
    mkdir releases
    files=()
    for arch in iphoneos-arm64 iphoneos-arm64e; do
      files+=("${package}_${version}_${arch}.deb")
    done
    gh release download "$tag" --repo "$GITHUB_REPOSITORY" --dir releases \
      --pattern SHA256SUMS --pattern "${files[0]}" --pattern "${files[1]}"
    for file in "${files[@]}"; do
      arch=${file##*_}; arch=${arch%.deb}
      if ! (cd releases && sha256sum "$file") | grep -Fxqf - releases/SHA256SUMS; then
        echo "::error::Missing or incorrect SHA256 for $file" >&2
        exit 1
      fi
      if [[ $(dpkg-deb -f "releases/$file" Package) != "$package" ||
            $(dpkg-deb -f "releases/$file" Version) != "$version" ||
            $(dpkg-deb -f "releases/$file" Architecture) != "$arch" ]]; then
        echo "::error::Invalid package metadata for $file" >&2
        exit 1
      fi
      echo "Verified $file"
    done
    apt-ftparchive packages releases > "${work_dir:?}/release-packages"
    for file in "${files[@]}"; do
      grep -Fxq "Filename: releases/$file" "$work_dir/release-packages" || {
        echo "::error::Package index omitted $file" >&2
        exit 1
      }
    done
    # Enrich the index only; never alter the signed release assets.
    depiction="https://wingch.github.io/Ve/depictions/$package/"
    awk -v base="$depiction" '
      /^(Depiction|SileoDepiction|Icon):/ { next }
      /^Package: / {
        print
        print "Depiction: " base
        print "SileoDepiction: " base "depiction.json"
        print "Icon: " base "icon.png"
        count++
        next
      }
      {print}
      END {if (count != 2) exit 1}
    ' "$work_dir/release-packages" >> "${work_dir:?}/Packages"
  )
fi

# A package with no Section is filed under nothing; refuse it here.
awk '
  BEGIN { RS = ""; FS = "\n" }
  {
    package = ""; section = ""
    for (field = 1; field <= NF; field++) {
      if ($field ~ /^Package: /) package = substr($field, 10)
      if ($field ~ /^Section: /) section = substr($field, 10)
    }
    if (package != "" && section == "") {
      printf "Package %s has no Section field, which package managers file it by.\n", package > "/dev/stderr"
      exit 1
    }
  }
' "$work_dir/Packages"

xz -9e -c "$work_dir/Packages" > "$work_dir/Packages.xz"
mkdir -p "$work_dir/indexes"
cp "$work_dir/Packages" "$work_dir/Packages.xz" "$work_dir/indexes/"

# Release is written beside the indexes, never among them, so it does
# not hash itself.
apt-ftparchive \
  -o APT::FTPArchive::Release::Origin="$owner" \
  -o APT::FTPArchive::Release::Label="$name" \
  -o APT::FTPArchive::Release::Suite="stable" \
  -o APT::FTPArchive::Release::Version="1.0" \
  -o APT::FTPArchive::Release::Codename="$name" \
  -o APT::FTPArchive::Release::Architectures="iphoneos-arm iphoneos-arm64 iphoneos-arm64e" \
  -o APT::FTPArchive::Release::Components="main" \
  -o APT::FTPArchive::Release::Description="Packages from $owner" \
  release "$work_dir/indexes" > "$work_dir/Release"

if ((${#packages[@]} > 0)); then
  mkdir -p "$site_dir/debs"
  cp "${packages[@]}" "$site_dir/debs/"
fi
for file in index.html CydiaIcon.png sileo-featured.json; do
  if [[ -f "$file" ]]; then
    cp "$file" "$site_dir/"
  fi
done
# The project path is case sensitive. A standard HTTPS QR works with any manager.
if [[ -d depictions ]]; then
  cp -R depictions "${site_dir:?}/depictions"
fi
if [[ ${SYNC_VE_RELEASE:-0} == 1 ]]; then
  page="${site_dir:?}/depictions/${package:?}"
  cp Preferences/Resources/Icon@2x.png "${page:?}/icon.png"
  qrencode -t SVG --svg-path -m 4 --foreground=201838 -o "${site_dir:?}/qr.svg" \
    'https://wingch.github.io/Ve/'
  sed "s/@VERSION@/${version:?}/g" index.html > "${site_dir:?}/index.html"
  sed 's/<body>/<body class="details">/' "$site_dir/index.html" > "${page:?}/index.html"
  jq -e '.class == "DepictionTabView" and (.tabs | length >= 2) and
         all(.tabs[]; .tabname and .class == "DepictionStackView" and (.views | length > 0))' \
         "$page/depiction.json" >/dev/null
  for f in index.html qr.svg "depictions/$package/icon.png" "depictions/$package/index.html"; do
    test -s "$site_dir/$f"
  done
fi
cp "$work_dir/Packages" "$work_dir/Packages.xz" "$work_dir/Release" "$site_dir/"
# Pages runs no Jekyll over the site.
touch "$site_dir/.nojekyll"

# Never on an empty path: an empty root would make this /_site.
rm -rf -- "${repository_root:?}/_site"
mv "$site_dir" "${repository_root:?}/_site"
echo "Built the APT repository in _site/ ($(awk '/^Package: / {n++} END {print n+0}' _site/Packages) packages)"
