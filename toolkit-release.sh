#!/usr/bin/env bash
# Local build, test and release of the BC-250 AppImage from this fork's bc250-toolkit branch.
# Nothing builds on GitHub: the AppImage is built here, tested on the board, and only then published.
# Every step runs in the existing podman container "kyty-build" (Ubuntu 24.04, ~/src mounted at /src).
#
#   ./toolkit-release.sh sync          merge MastaG's latest bc250 into bc250-toolkit and push it (build does it first)
#   ./toolkit-release.sh build         configure + build + install (podman container "kyty-build", Ubuntu 24.04,
#                                      clang, Qt 6.10.3), same flags as MastaG's CI for the BC-250 fork build
#   ./toolkit-release.sh hlx           HLX helper, HelixSR, patch files (same container, WineHQ stable's headers + wineg++)
#   ./toolkit-release.sh appimage      the AppImage + .zsync (updates from this fork) + .sha256, with the CI's checks
#   ./toolkit-release.sh all           the three above
#   ./toolkit-release.sh test-install  put it where the BC-250 toolkit installs Kyty (the current one is backed up)
#   ./toolkit-release.sh publish       release it on GitHub (gh), with this fork's own notes; HEAD must be pushed
#   ./toolkit-release.sh status        what is built, the tag, the checksum
#
# Paths: $SRC_ROOT (default: this repo's parent) holds KytyPS5-Native, uapi-host/include (kernel 7.3 UAPI headers)
# and bc250-emulators (cloned on first use). Output: _Build-release/ in this repo.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_ROOT="${SRC_ROOT:-$(dirname "$HERE")}"
REPO_NAME="$(basename "$HERE")"
GH_REPO="${GH_REPO:-rpf16rj/KytyPS5-Native}"
UPSTREAM_URL="https://github.com/MastaG/KytyPS5-Native.git"
EMU_URL="https://github.com/MastaG/bc250-emulators.git"
CONTAINER="${KYTY_CONTAINER:-kyty-build}"
QT_VER=6.10.3
OUT_REL=_Build-release
OUT="$HERE/$OUT_REL"
ASSET=KytyPS5-Native-x86_64.AppImage
KYTY_DIR="${KYTY_DIR:-$HOME/Applications/kytyps5-native}"

die() { echo "toolkit-release: ERROR: $*" >&2; exit 1; }
log() { echo "toolkit-release: $*"; }

in_build() { # runs a bash script in the build container, at the repo
    podman start "$CONTAINER" > /dev/null 2>&1 || die "container $CONTAINER not found (podman ps -a)"
    podman exec -w "/src/$REPO_NAME" "$CONTAINER" bash -euc "$1"
}

tag_file() { cat "$OUT/RELEASE_TAG" 2>/dev/null || true; }

# MastaG's latest bc250 merged into bc250-toolkit (and pushed to the fork) before every build.
cmd_sync() {
    [ "$(git -C "$HERE" branch --show-current)" = bc250-toolkit ] || die "not on bc250-toolkit"
    git -C "$HERE" diff --quiet HEAD -- . ':(exclude)_Build*' || die "uncommitted changes: commit them first"
    git -C "$HERE" fetch -q "$UPSTREAM_URL" bc250:refs/remotes/upstream/bc250 || die "fetching MastaG's bc250 failed"
    local up n; up=$(git -C "$HERE" rev-parse --short=8 refs/remotes/upstream/bc250)
    n=$(git -C "$HERE" rev-list --count HEAD..refs/remotes/upstream/bc250)
    if [ "$n" = 0 ]; then
        log "sync: already has MastaG's bc250 ($up)"
    else
        log "sync: merging $n new commit(s) of MastaG's bc250 ($up)"
        git -C "$HERE" merge -q --no-edit -m "Merge MastaG's bc250 ($up) into bc250-toolkit" refs/remotes/upstream/bc250 ||
            die "merge conflict — resolve it (git status), commit, then run build again"
    fi
    git -C "$HERE" push -q "https://github.com/$GH_REPO.git" bc250-toolkit || die "push to $GH_REPO failed"
}

cmd_build() {
    [ -d "$SRC_ROOT/uapi-host/include" ] || die "missing $SRC_ROOT/uapi-host/include"
    [ "${SKIP_SYNC:-0}" = 1 ] || cmd_sync
    local sha tag dirty=""
    sha=$(git -C "$HERE" rev-parse --short=7 HEAD)
    git -C "$HERE" diff --quiet HEAD -- . ':(exclude)_Build*' || dirty="-dirty"
    tag="bc250-toolkit-$(date -u +%Y%m%d-%H%M)-$sha$dirty"
    mkdir -p "$OUT"
    log "build $tag (log: $OUT_REL/build.log)"
    in_build "
        export DEBIAN_FRONTEND=noninteractive
        need=()
        for p in clang lld llvm glslang-tools libasound2-dev libdbus-1-dev libgl1-mesa-dev libpulse-dev libudev-dev \
                 libwayland-dev libx11-dev libxcursor-dev libxext-dev libxfixes-dev libxi-dev libxkbcommon-dev \
                 libxrandr-dev libxss-dev libxtst-dev pkg-config wayland-protocols python3-venv git file zsync \
                 libfontconfig1 libegl1 libxkbcommon-x11-0 libxcb-cursor0 libxcb-icccm4 libxcb-keysyms1 libxcb-shape0 \
                 libxcb-dri3-dev libxcb-present-dev; do
            dpkg -s \$p > /dev/null 2>&1 || need+=(\$p)
        done
        [ \${#need[@]} -eq 0 ] || { apt-get update -q && apt-get install -y -q --no-install-recommends \"\${need[@]}\"; }
        if [ ! -d /opt/Qt/$QT_VER/gcc_64 ]; then
            python3 -m venv /opt/aqt && /opt/aqt/bin/pip install -q aqtinstall
            /opt/aqt/bin/aqt install-qt linux desktop $QT_VER linux_gcc_64 -O /opt/Qt
        fi
        # FetchContent patches its sources in place: after an interrupted or repeated configure
        # they are already patched and the patch step fails. Put them back first.
        for d in $OUT_REL/linux/_deps/*-src; do
            [ -d \"\$d/.git\" ] || continue
            git -C \"\$d\" checkout -q -- . && git -C \"\$d\" clean -qfd
        done
        rm -f $OUT_REL/linux/_deps/*-subbuild/*-populate-prefix/src/*-populate-stamp/*-populate-patch
        # A cache made before llvm was installed keeps llvm-ar as NOTFOUND (the LTO link fails): start it over.
        if grep -qs '_AR:FILEPATH=.*NOTFOUND' $OUT_REL/linux/CMakeCache.txt; then rm -f $OUT_REL/linux/CMakeCache.txt; fi
        F='-march=x86-64-v3 -mtune=znver2 -isystem /src/uapi-host/include'
        CFLAGS=\"\$F\" CXXFLAGS=\"\$F\" cmake -S . -B $OUT_REL/linux -G Ninja \
            -DKYTY_NATIVE_UPSCALER=ON \
            -DCMAKE_BUILD_TYPE=Release -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
            -DKYTY_BUILD_ORIGIN=Fork -DKYTY_BUILD_REPOSITORY=$GH_REPO -DKYTY_RELEASE_TAG=$tag \
            -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
            -DCMAKE_PREFIX_PATH=/opt/Qt/$QT_VER/gcc_64 > $OUT_REL/configure.log 2>&1
        cmake --build $OUT_REL/linux --target launcher --parallel \$(nproc) > $OUT_REL/build.log 2>&1
        rm -rf $OUT_REL/install
        cmake --install $OUT_REL/linux --prefix $OUT_REL/install > $OUT_REL/install.log 2>&1
        # The CI's checks of the install tree.
        test -x $OUT_REL/install/kyty_launcher && test -x $OUT_REL/install/kyty_emulator
        test -x $OUT_REL/install/kyty_updater && test -x $OUT_REL/install/kyty-lodhw
        test -z \"\$(file $OUT_REL/install/kyty_* | grep 'not stripped')\"
        readelf -d $OUT_REL/install/kyty_launcher | grep -q 'RPATH.*\\\$ORIGIN/lib'
        $OUT_REL/install/kyty_emulator --help > /dev/null
    " || die "build failed — see $OUT_REL/configure.log / build.log"
    echo "$tag" > "$OUT/RELEASE_TAG"
    git -C "$HERE" rev-parse HEAD > "$OUT/RELEASE_COMMIT"
    log "build OK: $tag"
}

cmd_hlx() {
    [ -d "$OUT/install" ] || die "run build first"
    log "HLX helper, HelixSR and patches (in $CONTAINER, WineHQ stable)..."
    in_build "
        export DEBIAN_FRONTEND=noninteractive
        # The helper needs a current Wine (Ubuntu's 9.0 headers lack IID_PPV_ARGS): WineHQ's wine-stable-dev
        # (headers + import libs in /opt/wine-stable) plus winegcc/winebuild built from the same Wine release,
        # since WineHQ's packages do not ship them. Done once; the container keeps it.
        export PATH=/opt/wine-stable/bin:\$PATH
        if ! command -v wineg++ > /dev/null || ! command -v bsdtar > /dev/null; then
            apt-get update -q && apt-get install -y -q --no-install-recommends ca-certificates curl g++ make flex bison \
                xz-utils libarchive-tools
            mkdir -pm755 /etc/apt/keyrings
            curl -fsSL -o /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key
            curl -fsSL -o /etc/apt/sources.list.d/winehq-noble.sources \
                https://dl.winehq.org/wine-builds/ubuntu/dists/noble/winehq-noble.sources
            dpkg --add-architecture i386 && apt-get update -q
            apt-get install -y -q --no-install-recommends wine-stable-dev
            v=\$(dpkg-query -W -f='\${Version}' wine-stable-dev | cut -d. -f1,2)   # 11.0.0.0~noble-1 -> 11.0
            mkdir -p /opt/wine-src && cd /opt/wine-src
            curl -fsSL -o wine-\$v.tar.xz https://dl.winehq.org/wine/source/\${v%%.*}.0/wine-\$v.tar.xz
            rm -rf wine-\$v && tar xf wine-\$v.tar.xz && cd wine-\$v
            ./configure -q --prefix=/opt/wine-stable --enable-win64 --without-x --without-freetype --without-mingw \
                --disable-tests
            make -j\$(nproc) tools/winegcc/winegcc tools/winebuild/winebuild
            install -Dm755 tools/winegcc/winegcc /opt/wine-stable/bin/winegcc
            install -Dm755 tools/winebuild/winebuild /opt/wine-stable/bin/winebuild
            ln -sf winegcc /opt/wine-stable/bin/wineg++
            cd /src/KytyPS5-Native
        fi
        rm -rf $OUT_REL/hlx-extras
        packaging/appimage/hlx-extras.sh $OUT_REL/hlx-extras" > "$OUT/hlx.log" 2>&1 || die "hlx failed — see $OUT_REL/hlx.log"
    log "hlx OK"
}

cmd_appimage() {
    local tag; tag=$(tag_file); [ -n "$tag" ] || die "run build first"
    [ -d "$OUT/hlx-extras" ] || die "run hlx first"
    if [ -d "$SRC_ROOT/bc250-emulators/.git" ]; then
        git -C "$SRC_ROOT/bc250-emulators" pull -q --ff-only || log "bc250-emulators: pull failed, using the local copy"
    else
        git clone -q --depth 1 "$EMU_URL" "$SRC_ROOT/bc250-emulators"
    fi
    log "AppImage $tag..."
    in_build "
        chmod a+x $OUT_REL/install/kyty_launcher $OUT_REL/install/kyty_emulator $OUT_REL/install/kyty-lodhw \
            $OUT_REL/install/kytyps5-run.sh $OUT_REL/install/kyl4conv
        rm -rf $OUT_REL/appimage && mkdir -p $OUT_REL/appimage
        HLX_EXTRAS=$OUT_REL/hlx-extras \
        UPDATE_INFO='gh-releases-zsync|${GH_REPO%%/*}|KytyPS5-Native|latest|$ASSET.zsync' \
            packaging/appimage/build-appimage.sh $OUT_REL/install '$tag' \
            /src/bc250-emulators/packages/kytyps5-native-git/kytyps5-steam-sync $OUT_REL/appimage/$ASSET
        # The CI's checks: it starts (without FUSE) and copies its program with everything in place.
        cd $OUT_REL/appimage
        export HOME=\$(mktemp -d) APPIMAGE_EXTRACT_AND_RUN=1
        ./$ASSET --version
        ./$ASSET --help > /dev/null
        { ./$ASSET --add-shortcuts 2>&1 || true; } | grep -q usage
        ./$ASSET --upscaler-scan --help > /dev/null || true
        test -s $ASSET.zsync
        test -x \"\$HOME/.local/share/KytyPS5-Native/appimage/kytyps5-run.sh\"
        test -s \"\$HOME/.local/share/KytyPS5-Native/appimage/hlx/hlx_server.exe.so\"
        ls \"\$HOME/.local/share/KytyPS5-Native/appimage/helixsr/\"HelixSR-*.zip > /dev/null
        ls \"\$HOME/.local/share/KytyPS5-Native/appimage/patches/\"*.xml > /dev/null
        rm -rf \"\$HOME\"
        sha256sum $ASSET > $ASSET.sha256" > "$OUT/appimage.log" 2>&1 || die "appimage failed — see $OUT_REL/appimage.log"
    log "AppImage OK: $OUT_REL/appimage/$ASSET ($(cut -c1-16 "$OUT/appimage/$ASSET.sha256")…)"
}

cmd_test_install() {
    local img="$OUT/appimage/$ASSET" tag; tag=$(tag_file)
    [ -f "$img" ] || die "run appimage first"
    mkdir -p "$KYTY_DIR"
    if [ -f "$KYTY_DIR/$ASSET" ]; then
        local bak="$KYTY_DIR/$ASSET.before-$(cat "$KYTY_DIR/RELEASE" 2>/dev/null || echo unknown)"
        cp -a "$KYTY_DIR/$ASSET" "$bak"
        cp -a "$KYTY_DIR/RELEASE" "$bak.RELEASE" 2>/dev/null || true
        log "previous AppImage kept as $bak"
    fi
    install -m 0755 "$img" "$KYTY_DIR/$ASSET.part" && mv -f "$KYTY_DIR/$ASSET.part" "$KYTY_DIR/$ASSET"
    echo "$tag" > "$KYTY_DIR/RELEASE"
    echo "$GH_REPO" > "$KYTY_DIR/SOURCE"
    log "installed $tag to $KYTY_DIR — start a game from Steam to test it"
}

cmd_publish() {
    local tag commit img="$OUT/appimage/$ASSET" prev notes
    tag=$(tag_file); commit=$(cat "$OUT/RELEASE_COMMIT" 2>/dev/null || true)
    [ -f "$img" ] && [ -f "$img.zsync" ] && [ -f "$img.sha256" ] || die "run appimage first"
    case "$tag" in *-dirty) die "$tag was built from uncommitted changes: commit, push and rebuild" ;; esac
    [ "$commit" = "$(git -C "$HERE" rev-parse HEAD)" ] || die "HEAD moved since the build: rebuild"
    (cd "$OUT/appimage" && sha256sum -c --quiet "$ASSET.sha256") || die "checksum mismatch"
    git -C "$HERE" fetch -q "https://github.com/$GH_REPO.git" bc250-toolkit
    git -C "$HERE" merge-base --is-ancestor "$commit" FETCH_HEAD || die "push $commit to $GH_REPO bc250-toolkit first"
    gh release view "$tag" --repo "$GH_REPO" > /dev/null 2>&1 && die "release $tag already exists"

    git -C "$HERE" fetch -q "$UPSTREAM_URL" bc250:refs/remotes/upstream/bc250 || true
    prev=$(gh release list --repo "$GH_REPO" --limit 50 --json tagName \
             --jq '[.[] | select(.tagName | startswith("bc250-toolkit-"))][0].tagName // ""')
    notes="$OUT/notes.md"
    {
        sed -e "s|@VERSION@|$tag|g" -e "s|@REPOSITORY@|$GH_REPO|g" "$HERE/packaging/appimage/RELEASE-NOTES-toolkit.md"
        echo
        if git -C "$HERE" rev-parse -q --verify refs/remotes/upstream/bc250 > /dev/null; then
            echo "## Changes on top of MastaG's bc250"
            echo
            git -C "$HERE" log --no-merges --format='- %s (%h)' "refs/remotes/upstream/bc250..$commit" | sed -n 1,80p
            echo
            echo "Based on MastaG's bc250 at $(git -C "$HERE" merge-base refs/remotes/upstream/bc250 "$commit" | cut -c1-8)."
            echo
        fi
        if [ -n "$prev" ] && git -C "$HERE" fetch -q "https://github.com/$GH_REPO.git" "refs/tags/$prev:refs/tags/$prev" 2>/dev/null; then
            echo "## Changes since $prev"
            echo
            git -C "$HERE" log --no-merges --format='- %s (%h)' "$prev..$commit" | sed -n 1,80p
            echo
        fi
        echo "Built locally from $commit and tested on a BC-250 before publishing. SHA-256: \`$(cut -d' ' -f1 "$img.sha256")\`"
    } > "$notes"
    cat "$notes"
    echo
    read -rp "Publish $tag on $GH_REPO as the latest release? [y/N] " ok
    [ "$ok" = y ] || [ "$ok" = Y ] || die "not published"
    gh release create "$tag" "$img" "$img.zsync" "$img.sha256" --repo "$GH_REPO" --target "$commit" \
        --latest --title "KytyPS5-Native BC-250 $tag (toolkit)" --notes-file "$notes"
    # The 10 newest toolkit releases stay; older ones go with their tags.
    gh release list --repo "$GH_REPO" --limit 100 --json tagName,createdAt \
        --jq '[.[] | select(.tagName | startswith("bc250-toolkit-"))] | sort_by(.createdAt) | reverse | .[10:][] | .tagName' |
        while read -r old; do log "removing $old"; gh release delete "$old" --cleanup-tag --yes --repo "$GH_REPO"; done
    log "published: https://github.com/$GH_REPO/releases/tag/$tag"
}

cmd_status() {
    local tag; tag=$(tag_file)
    echo "tag:      ${tag:-none (run build)}"
    echo "commit:   $(cat "$OUT/RELEASE_COMMIT" 2>/dev/null || echo -) (HEAD $(git -C "$HERE" rev-parse HEAD))"
    echo "install:  $([ -x "$OUT/install/kyty_emulator" ] && echo yes || echo no)"
    echo "hlx:      $([ -d "$OUT/hlx-extras" ] && echo yes || echo no)"
    echo "appimage: $(cat "$OUT/appimage/$ASSET.sha256" 2>/dev/null || echo no)"
    echo "on board: $(cat "$KYTY_DIR/RELEASE" 2>/dev/null || echo -) ($(cat "$KYTY_DIR/SOURCE" 2>/dev/null || echo -))"
}

case "${1:-}" in
    sync) cmd_sync ;;
    build) cmd_build ;;
    hlx) cmd_hlx ;;
    appimage) cmd_appimage ;;
    all) cmd_build; cmd_hlx; cmd_appimage ;;
    test-install) cmd_test_install ;;
    publish) cmd_publish ;;
    status) cmd_status ;;
    *) sed -n 2,15p "$0"; exit 1 ;;
esac
