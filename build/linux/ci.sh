#!/bin/bash
#
# The Linux job of CI (T-267), run inside the build container (build/linux/container.sh, image minimum = Ubuntu 24.04
# of build/linux/Containerfile, edge = Arch of build/linux/Containerfile.arch), the same way locally:
#
#   build/linux/container.sh --export-always --export artifacts/ci -- bash build/linux/ci.sh minimum
#   build/linux/container.sh --distro arch --export-always --export artifacts/ci -- bash build/linux/ci.sh edge
#
# As the Windows and macOS jobs of .github/workflows/ci.yml: build Release and Debug, the tests of every project except the
# browser end-to-end tests (LayerPeek.E2E.Tests) with TRX results, the allocation-sensitive tests in processes of their
# own (T-220), and the Native AOT publish of linux-x64; on minimum also the check that nothing of the publish needs a
# glibc newer than 2.39 (T-264; the edge build needs the newer glibc of Arch by design). Everything the job leaves for
# CI is in artifacts/ci: TestResults/ (TRX per module) and snapshot-failures/ (the images of failed UI snapshots), also
# when a step failed. Every step runs; the script ends with the first failure's exit code.
set -uo pipefail

variant="${1:-}"
if [[ "$variant" != minimum && "$variant" != edge ]]; then
    echo "usage: $0 minimum|edge" >&2
    exit 2
fi

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
out="artifacts/ci"
rm -rf "$out"
mkdir -p "$out/TestResults" "$out/snapshot-failures"
results="$PWD/$out/TestResults"
# The temp folder of the test processes, where the UI tests leave the images of failed snapshots.
export TMPDIR="${TMPDIR:-/tmp}"
export LAYERPEEK_CI=1
status=0

step() {
    local name="$1"
    shift
    echo "::group::$name"
    "$@"
    local code=$?
    echo "::endgroup::"
    if [[ $code -ne 0 ]]; then
        echo "::error::$name failed with exit code $code."
        [[ $status -eq 0 ]] && status=$code
    fi
    return $code
}

describe() {
    echo "Variant: $variant"
    (. /etc/os-release && echo "System: $PRETTY_NAME")
    ldd --version | head -n 1
    echo "CPUs: $(nproc)"
    dotnet --version
}

# The solution filter of every project except the browser end-to-end tests (exactly one).
write_filter() {
    local projects
    mapfile -t projects < <(dotnet sln LayerPeek.slnx list | grep '\.csproj$')
    local kept=()
    for project in "${projects[@]}"; do
        [[ "$(basename "$project")" == LayerPeek.E2E.Tests.csproj ]] || kept+=("$project")
    done
    if (( ${#projects[@]} == 0 || ${#projects[@]} - ${#kept[@]} != 1 )); then
        echo "Expected exactly one LayerPeek.E2E.Tests.csproj among the ${#projects[@]} projects of LayerPeek.slnx." >&2
        return 1
    fi
    {
        printf '{ "solution": { "path": "%s", "projects": [' "$PWD/LayerPeek.slnx"
        local first=1
        for project in "${kept[@]}"; do
            (( first )) || printf ','
            printf '"%s"' "$project"
            first=0
        done
        printf '] } }\n'
    } > "$out/ci-tests.slnf"
}

glibc_check() {
    # The newest glibc any file of the publish needs (objdump -T, only the references *UND*).
    local newest
    newest="$(for file in artifacts/ci/publish/LayerPeek artifacts/ci/publish/*.so*; do objdump -T "$file"; done \
        | grep '\*UND\*' | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -V | tail -n 1)"
    echo "Newest glibc needed: $newest"
    if [[ "$(printf '%s\n2.39\n' "$newest" | sort -V | tail -n 1)" != 2.39 ]]; then
        echo "The linux-x64 publish needs glibc $newest, newer than 2.39 (Ubuntu 24.04)." >&2
        return 1
    fi
}

step "Describe the container" describe
step "Build (Release)" dotnet build LayerPeek.slnx -c Release
if step "Build (Debug)" dotnet build LayerPeek.slnx -c Debug && step "Write the test filter" write_filter; then
    step "Test (Debug, without the browser end-to-end tests)" dotnet test --solution "$out/ci-tests.slnf" -c Debug --no-build --no-progress \
        --filter-not-trait "Category=AllocationSensitive" --results-directory "$results" --results-directory-layout per-module --report-xunit-trx
    step "Test the allocation-sensitive tests (Debug, in their own processes)" dotnet test --solution "$out/ci-tests.slnf" -c Debug --no-build --no-progress \
        --filter-trait "Category=AllocationSensitive" --results-directory "$results" --results-directory-layout per-module --report-xunit-trx
fi
if step "Publish Native AOT (linux-x64)" dotnet publish src/LayerPeek.App -c Release -r linux-x64 -o "$out/publish" -warnaserror && [[ "$variant" == minimum ]]; then
    step "Check the glibc of the publish (at most 2.39)" glibc_check
fi
# The images of failed UI snapshots (tests/LayerPeek.App.UiTests leaves them in the temp folder of the test processes).
find "$TMPDIR" -maxdepth 2 -path "$TMPDIR/LayerPeek.App.UiTests*" -name '*.png' -exec cp --parents {} "$out/snapshot-failures/" \; 2> /dev/null || true
rm -rf "$out/publish"
exit $status
