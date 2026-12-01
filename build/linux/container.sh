#!/usr/bin/env bash
# Runs a command in the shared Linux build container (T-255, build/linux/Containerfile: Ubuntu 24.04, glibc 2.39).
#
#   build/linux/container.sh [--rebuild] [--] <command> [args...]
#   build/linux/container.sh dotnet build -p:LayerPeekFFmpegEnabled=false
#   build/linux/container.sh dotnet test -p:LayerPeekFFmpegEnabled=false
#   build/linux/container.sh bash                    # a shell in the container
#
# Before every run the files of the working copy that git knows (tracked, also uncommitted changes, and new files that
# are not ignored) are streamed into a volume of the container (tar, then rsync --delete; the host directory is never
# mounted, so its permissions and ignored private folders do not matter). The container keeps its own bin/, obj/ and
# artifacts/ and never touches the host's: they hold different paths (project.assets.json) and must not be shared.
# The NuGet cache is a second volume, the FFmpeg build cache (~/.cache/LayerPeek.Build, T-256) a third one, so FFmpeg is
# compiled once per image and not on every run. The volumes belong to this working copy and image (named after a hash of
# its path and the distribution).
#
# Engine: Podman when installed (rootless), else Docker; LAYERPEEK_CONTAINER_ENGINE=podman|docker overrides it.
# --rebuild builds the image again (otherwise only when the image of this SDK version and Containerfile is missing).
# --reset removes the volumes of this working copy first (a clean build).
# --export <path> copies <path> (relative to the repository, e.g. tests/LayerPeek.App.UiTests/Snapshots/linux) from the
# container back into the working copy after the command succeeded (owned by the host user; repeatable).
# --export-always exports also after the command failed (CI: the test results, T-265); the exit code stays the command's.
# --distro ubuntu|arch: the image, ubuntu (default, build/linux/Containerfile, Ubuntu 24.04: the minimum, releases) or arch
# (build/linux/Containerfile.arch, archlinux:latest: the edge job of CI, T-265).
# CI (T-265): LAYERPEEK_CONTAINER_NUGET_DIR and LAYERPEEK_CONTAINER_BUILD_CACHE_DIR bind host folders (cached by
# actions/cache) instead of the NuGet and FFmpeg volumes; they are made writable for the build user of the image.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
containerfile="$repo_root/build/linux/Containerfile"

rebuild=false
reset=false
export_always=false
distro=ubuntu
exports=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --rebuild) rebuild=true; shift ;;
        --reset) reset=true; shift ;;
        --export-always) export_always=true; shift ;;
        --distro)
            if [[ $# -lt 2 || ( "$2" != ubuntu && "$2" != arch ) ]]; then
                echo "--distro needs ubuntu or arch." >&2
                exit 2
            fi
            distro="$2"; shift 2 ;;
        --export)
            if [[ $# -lt 2 || -z "$2" || "$2" == /* || "$2" == *..* ]]; then
                echo "--export needs a path relative to the repository (without '..')." >&2
                exit 2
            fi
            exports+=("${2%/}"); shift 2 ;;
        --) shift; break ;;
        -h|--help) sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) break ;;
    esac
done

if [[ $# -eq 0 ]]; then
    echo "Usage: build/linux/container.sh [--rebuild] [--reset] [--export <path>]... [--] <command> [args...]" >&2
    exit 2
fi

engine="${LAYERPEEK_CONTAINER_ENGINE:-}"
if [[ -z "$engine" ]]; then
    if command -v podman >/dev/null 2>&1; then
        engine=podman
    elif command -v docker >/dev/null 2>&1; then
        engine=docker
    else
        echo "Neither Podman nor Docker is installed (see docs/prerequisites.md, section Linux)." >&2
        exit 1
    fi
elif [[ "$engine" != podman && "$engine" != docker ]]; then
    echo "LAYERPEEK_CONTAINER_ENGINE must be podman or docker, not '$engine'." >&2
    exit 2
fi

# The SDK version of global.json ("version": "11.0.100"), without a JSON tool on the host.
sdk_version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$repo_root/global.json" | head -n 1)"
if [[ -z "$sdk_version" ]]; then
    echo "No SDK version found in $repo_root/global.json." >&2
    exit 1
fi

# The tag names the SDK and a hash of the Containerfile, so a changed Containerfile builds a new image by itself.
if [[ "$distro" == arch ]]; then
    containerfile="$repo_root/build/linux/Containerfile.arch"
fi
recipe="$(sha256sum "$containerfile" | cut -c1-8)"
if [[ "$distro" == arch ]]; then
    image="localhost/layerpeek-build:arch-sdk$sdk_version-$recipe"
else
    image="localhost/layerpeek-build:ubuntu24.04-sdk$sdk_version-$recipe"
fi
if $rebuild || ! "$engine" image inspect "$image" >/dev/null 2>&1; then
    "$engine" build --build-arg "DOTNET_SDK_VERSION=$sdk_version" -t "$image" -f "$containerfile" "$repo_root/build/linux"
fi

# One pair of volumes per working copy, so that two clones never share build output.
key="$(printf '%s' "$repo_root" | sha256sum | cut -c1-12)"
suffix=""
[[ "$distro" == ubuntu ]] || suffix="-$distro"
work_volume="layerpeek-work-$key$suffix"
nuget_volume="layerpeek-nuget-$key$suffix"
build_cache_volume="layerpeek-buildcache-$key$suffix"
if $reset; then
    "$engine" volume rm -f "$work_volume" "$nuget_volume" "$build_cache_volume" >/dev/null 2>&1 || true
fi

if ! git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "$repo_root is not a git working copy (git is needed to know which files to copy)." >&2
    exit 1
fi

nuget_mount="$nuget_volume"
if [[ -n "${LAYERPEEK_CONTAINER_NUGET_DIR:-}" ]]; then
    mkdir -p "$LAYERPEEK_CONTAINER_NUGET_DIR" && chmod 777 "$LAYERPEEK_CONTAINER_NUGET_DIR"
    nuget_mount="$LAYERPEEK_CONTAINER_NUGET_DIR"
fi
build_cache_mount="$build_cache_volume"
if [[ -n "${LAYERPEEK_CONTAINER_BUILD_CACHE_DIR:-}" ]]; then
    mkdir -p "$LAYERPEEK_CONTAINER_BUILD_CACHE_DIR" && chmod 777 "$LAYERPEEK_CONTAINER_BUILD_CACHE_DIR"
    build_cache_mount="$LAYERPEEK_CONTAINER_BUILD_CACHE_DIR"
fi
volumes=(-v "$work_volume:/work" -v "$nuget_mount:/home/build/.nuget" -v "$build_cache_mount:/home/build/.cache/LayerPeek.Build")

# 1) Sync: the files git knows, without the ones deleted in the working copy, as a tar stream on stdin.
(
    cd "$repo_root"
    git ls-files -z --cached --others --exclude-standard |
        while IFS= read -r -d '' file; do
            if [[ -e "$file" || -L "$file" ]]; then
                printf '%s\0' "$file"
            fi
        done |
        tar --null --no-recursion -T - -cf -
) | "$engine" run --rm -i "${volumes[@]}" "$image" bash -c '
    set -euo pipefail
    stage="$(mktemp -d)"
    tar -xf - -C "$stage"
    rsync -a --delete --filter="P bin/" --filter="P obj/" --filter="P artifacts/" "$stage/" /work/
    rm -rf "$stage"'

# 2) The command, interactive when the terminal is. --init (T-255): a small init process is PID 1 and reaps orphaned
# processes; .NET as PID 1 fails fast with "Error while reaping child" when the test hosts end their children.
tty_args=()
if [[ -t 0 && -t 1 ]]; then
    tty_args=(-it)
fi

if [[ ${#exports[@]} -eq 0 ]]; then
    exec "$engine" run --rm --init "${tty_args[@]}" "${volumes[@]}" -w /work "$image" "$@"
fi

"$engine" run --rm --init "${tty_args[@]}" "${volumes[@]}" -w /work "$image" "$@" && status=0 || status=$?
if [[ $status -ne 0 ]] && ! $export_always; then
    exit "$status"
fi

# 3) Export: the requested paths back into the working copy, written by the host user.
for path in "${exports[@]}"; do
    "$engine" run --rm "${volumes[@]}" -w /work "$image" tar -cf - -- "$path" | tar -xf - -C "$repo_root"
    echo "Exported $path"
done
exit "$status"
