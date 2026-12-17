#!/usr/bin/env bash
# Buduje lokalnie pakiety do wydania, do dist/:
#   dist/whatevr-kde_<wersja>_amd64.deb             Debian 13+/Ubuntu 25.04+  (Docker: Debian 13, glibc 2.41)
#   dist/Whatevr_KDE-<wersja>-x86_64.AppImage       inne dystrybucje, glibc >= 2.41 (Docker: Debian 13)
#   dist/whatevr-kde-<wersja>-1-x86_64.pkg.tar.zst  Arch/CachyOS (na Archu/CachyOS natywnie, x86-64-v3;
#                                                  gdzie indziej Docker: archlinux:latest)
#   dist/whatevr-kde-<wersja>-1-x86_64_v3.pkg.tar.zst  CachyOS v3 (./build-local.sh arch-v3, tylko natywnie)
#   dist/whatevr-kde-<wersja>-x86_64.flatpak        dowolna dystrybucja z Flatpakiem (flatpak-builder na hoście)
# każdy z sumą .sha256. Cache (Go, źródła) zostaje w build-dist/, więc kolejne budowania są szybsze.
#
# Użycie:  ./build-local.sh                  # wszystko
#          ./build-local.sh deb appimage     # wybrane: deb, appimage, arch, arch-v3, flatpak
# Arch na hoście z pacmanem buduje się natywnie (packaging/arch/build-native.sh);
# ARCH_DOCKER=1 wymusza kontener.
#
# Silnik: docker lub podman (DOCKER=podman). Sieć: domyślnie hosta (DOCKER_NETWORK=bridge — mostek Dockera).
# Flatpak potrzebuje flatpak-builder i środowisk z Flathuba (patrz packaging/flatpak/README.md).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

VERSION="$(sed -nE 's/^project\(whatevr-kde VERSION ([0-9.]+).*/\1/p' CMakeLists.txt)"
TARGETS="${*:-deb appimage arch flatpak}"
for t in $TARGETS; do
    [[ "$t" =~ ^(deb|appimage|arch|arch-v3|flatpak)$ ]] || { echo "BŁĄD: nieznany cel '$t' (deb, appimage, arch, arch-v3, flatpak)" >&2; exit 1; }
done
has() { [[ " $TARGETS " == *" $1 "* ]]; }

# Arch natywnie, gdy host ma pacmana i makepkg (Arch, CachyOS, Manjaro…)
ARCH_NATIVE=0
if has arch && [[ -z "${ARCH_DOCKER:-}" ]] && command -v pacman >/dev/null && command -v makepkg >/dev/null; then
    ARCH_NATIVE=1
fi
if has arch-v3 && ! { command -v pacman >/dev/null && command -v makepkg >/dev/null; }; then
    echo "BŁĄD: arch-v3 buduje się tylko natywnie, na Archu/CachyOS (pacman i makepkg)" >&2
    exit 1
fi

ENGINE="${DOCKER:-docker}"
NET="${DOCKER_NETWORK:-host}"
if has deb || has appimage || { has arch && (( ! ARCH_NATIVE )); }; then
    command -v "$ENGINE" >/dev/null || { echo "BŁĄD: brak polecenia $ENGINE" >&2; exit 1; }
    if ! "$ENGINE" info >/dev/null 2>&1; then
        echo "BŁĄD: $ENGINE nie odpowiada (demon nie działa albo brak uprawnień)." >&2
        echo "  Demon wyłączony:        sudo systemctl enable --now docker" >&2
        echo "  Brak uprawnień (grupa): sudo usermod -aG docker \$USER  i ponowne zalogowanie" >&2
        echo "  Alternatywa bez demona: DOCKER=podman ./build-local.sh" >&2
        exit 1
    fi
fi
if has flatpak; then
    command -v flatpak-builder >/dev/null || { echo "BŁĄD: brak flatpak-builder (sudo pacman -S flatpak-builder)" >&2; exit 1; }
fi

mkdir -p build-dist dist
# dist/ zawiera tylko wynik bieżącego budowania danego celu (starsze wersje są na GitHub Releases)
has deb      && rm -f dist/*.deb dist/*.deb.sha256
has appimage && rm -f dist/*.AppImage dist/*.AppImage.sha256
has arch     && rm -f dist/*-x86_64.pkg.tar.zst dist/*-x86_64.pkg.tar.zst.sha256
has arch-v3  && rm -f dist/*-x86_64_v3.pkg.tar.zst dist/*-x86_64_v3.pkg.tar.zst.sha256
has flatpak  && rm -f dist/*.flatpak dist/*.flatpak.sha256

if has deb || has appimage; then
    IMAGE="whatevr-kde-build:trixie"
    "$ENGINE" build --network "$NET" -t "$IMAGE" docker
    deb_targets=""
    has deb && deb_targets+="deb "
    has appimage && deb_targets+="appimage"
    "$ENGINE" run --rm --network "$NET" --user "$(id -u):$(id -g)" \
        -e HOME=/tmp/home -e TARGETS="$deb_targets" -e APPIMAGE_EXTRACT_AND_RUN=1 \
        -v "$PWD:/src" "$IMAGE" bash packaging/docker-entry.sh
fi

if has arch && (( ARCH_NATIVE )); then
    bash packaging/arch/build-native.sh
elif has arch; then
    "$ENGINE" pull archlinux:latest >/dev/null
    "$ENGINE" run --rm --network "$NET" -v "$PWD:/src" archlinux:latest bash /src/packaging/arch/build-arch.sh
fi
if has arch-v3; then
    bash packaging/arch/build-native.sh v3
fi

if has flatpak; then
    id=io.github.damiankantorski.whatevr-kde
    WORK="$PWD/build-dist/flatpak" FLATPAK_INSTALL=0 sh packaging/flatpak/build-local.sh
    out="dist/whatevr-kde-$VERSION-x86_64.flatpak"
    flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
        build-dist/flatpak/repo "$out" "$id"
    (cd dist && sha256sum "$(basename "$out")" > "$(basename "$out").sha256")
fi

echo
ls -lh dist/
