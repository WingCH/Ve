#!/bin/bash
set -euo pipefail
: "${APELIN_PACKAGE_DIR:?run this through apelin_project_build}"
: "${APELIN_PROJECT_ROOT:?}" "${APELIN_BOOTSTRAP:?}" "${APELIN_ARCHITECTURE:?}"
: "${APELIN_BUILD_ID:?}" "${APELIN_CONFIGURATION:?}" "${TMPDIR:?}" "${APELIN_PREFIX?}"
work=$(mktemp -d "${TMPDIR:?}/ve.XXXXXX")
trap 'rm -rf -- "${work:?}"' EXIT
stage=${work:?}/stage
library=${stage:?}${APELIN_PREFIX}/Library
tweaks=$library/MobileSubstrate/DynamicLibraries
bundle=$library/PreferenceBundles/VEEnhancedPreferences.bundle
loader=$library/PreferenceLoader/Preferences
mkdir -p "$stage/DEBIAN" "$tweaks" "$bundle" "$loader"

id=$(sed -n 's/^Package: //p' control)
version=$(sed -n 's/^Version: //p' control)
: "${id:?}" "${version:?}"
# Match the original iOS minimum and keep all Theos settings out of this build.
export IPHONEOS_DEPLOYMENT_TARGET=14.0
flags=(-Iapelin/include -fobjc-arc -fblocks -Werror=unguarded-availability-new
       "-DAPELIN_PACKAGE_ID=\"$id\"" "-DAPELIN_BUILD_ID=\"$APELIN_BUILD_ID\"")
hook=(-Lapelin/stubs/"$APELIN_BOOTSTRAP" -lsubstrate)
case "$APELIN_BOOTSTRAP:$APELIN_ARCHITECTURE:$APELIN_PREFIX" in
    rootless:iphoneos-arm64:/var/jb)
        arches=(arm64 arm64e)
        flags+=(-DAPELIN_BOOTSTRAP_ROOTLESS=1)
        hook+=("-Wl,-rpath,$APELIN_PREFIX/Library/Frameworks") ;;
    roothide:iphoneos-arm64e:)
        arches=(arm64e)
        flags+=(-DAPELIN_BOOTSTRAP_ROOTHIDE=1) ;;
    *) echo 'Inconsistent bootstrap, architecture or prefix' >&2; exit 1 ;;
esac
case "$APELIN_CONFIGURATION" in
    debug) flags+=(-O0 -g) ;;
    release) flags+=(-Os) ;;
    *) exit 1 ;;
esac
sed "s/^Architecture:.*/Architecture: $APELIN_ARCHITECTURE/" control > "${stage:?}/DEBIAN/control"
cp Tweak/Core/VeCore.plist Tweak/Target/VeTarget.plist "${tweaks:?}/"
cp Preferences/Resources/* "${bundle:?}/"
cp Preferences/layout/Library/PreferenceLoader/Preferences/VEEnhancedPreferences.plist "${loader:?}/"

# Compile a shared source just once per slice, then link each product's original subset.
controllers=(Tweak/Target/Controllers/*.m Tweak/Target/Controllers/{Cells,Sorter}/*.m)
if [[ -d Tweak/Target/Controllers/Views ]]; then controllers+=(Tweak/Target/Controllers/Views/*.m); fi
prefs=(Preferences/{Controllers,Cells}/*.m)
frameworks=(-framework Foundation -framework CoreFoundation -framework UIKit -framework CoreGraphics -framework QuartzCore)
settings=(-Fapelin/stubs -framework Preferences)
for arch in "${arches[@]}"; do
    echo "Compile Ve ($APELIN_BOOTSTRAP / $arch)"
    obj=$work/$arch
    for src in Manager/*.m Utils/*.m Tweak/Core/VeCore.m Tweak/Target/VeTarget.m "${controllers[@]}" "${prefs[@]}" apelin/Loaded.m; do
        mkdir -p "$obj/${src%/*}"
        clang -arch "$arch" "${flags[@]}" -c "$src" -o "${obj:?}/${src%.m}.o"
    done
    link() {
        local name=$1
        shift
        clang -arch "$arch" -dynamiclib -install_name "@rpath/$name" "${frameworks[@]}" "$@" -o "${obj:?}/${name:?}"
    }
    common=("$obj"/Manager/*.o "$obj"/Utils/*.o "$obj/apelin/Loaded.o" -framework Security "${hook[@]}")
    link VeCore.dylib "$obj/Tweak/Core/VeCore.o" "${common[@]}"
    link VeTarget.dylib "$obj/Tweak/Target/VeTarget.o" "$obj"/Tweak/Target/Controllers/{,*/}*.o "${common[@]}" "${settings[@]}"
    link VEEnhancedPreferences "$obj"/Preferences/*/*.o "$obj"/Manager/{LogManager,Log,VEAIStore,VEAIPolicy}.o \
        "$obj"/Utils/{DateUtil,ImageUtil,StringUtil}.o "${settings[@]}"
done

finish() {
    local dest=$1 name=${1##*/} arch
    local -a slices=()
    for arch in "${arches[@]}"; do slices+=("$work/$arch/$name"); done
    # Same versioned user ABI marker required by scripts/verify-package-abi.py.
    local subtype
    subtype=$(od -An -tx4 -j8 -N4 "$work/arm64e/$name" | tr -d '[:space:]')
    [[ $subtype == 80000002 ]] || { echo "$name: unexpected arm64e subtype $subtype" >&2; exit 1; }
    if (( ${#slices[@]} > 1 )); then
        lipo -create "${slices[@]}" -output "${dest:?}"
    else
        cp "${slices[0]}" "${dest:?}"
    fi
    chmod 755 "${dest:?}"
    ldid -S "$dest"
    # The on-device lipo takes one architecture per -verify_arch invocation.
    for arch in "${arches[@]}"; do lipo "$dest" -verify_arch "$arch"; done
    echo "$name: $(lipo -archs "$dest")"
}
finish "$tweaks/VeCore.dylib"
finish "$tweaks/VeTarget.dylib"
finish "$bundle/VEEnhancedPreferences"

[[ $id =~ ^[a-z0-9][a-z0-9.+-]+$ && $version =~ ^[0-9][a-zA-Z0-9.+:~-]*$ ]] || exit 1
package=${APELIN_PACKAGE_DIR:?}/${id:?}_${version:?}_${APELIN_ARCHITECTURE:?}.deb
dpkg-deb -b --root-owner-group "$stage" "$package"
for field in Package Version Architecture; do
    expected=$(sed -n "s/^$field: //p" "$stage/DEBIAN/control")
    [[ $(dpkg-deb -f "$package" "$field") == "${expected:?}" ]]
done
# Validate the actual archive, not just the input tree.
dpkg-deb -x "$package" "${work:?}/check"
for file in "$tweaks"/Ve{Core,Target}.{dylib,plist} "$bundle"/* "$loader"/VEEnhancedPreferences.plist; do
    [[ -s $file ]] && cmp "$file" "$work/check/${file#"$stage/"}" || { echo "Package mismatch: $file" >&2; exit 1; }
done
echo "Verified $id $version ($APELIN_ARCHITECTURE)"
