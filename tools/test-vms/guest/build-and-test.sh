#!/usr/bin/env bash
# Shared guest layer of the test VMs (T-280, docs/test-vms.md): runs as the test user inside the VM
# (tools/test-vms/test-vms.ps1 build). Clones the repository from a git bundle the host copied in (no network
# credentials, unpushed commits work too), then builds and tests it like CI (.github/workflows/ci.yml): the
# allocation-sensitive tests (T-220) run in their own processes after the others, since they count the allocations of
# every thread of the test process.
#   build-and-test.sh BUNDLE REF
# Exit code: that of dotnet build when it failed, else the first failed test step's, else 0.
set -uo pipefail
bundle=${1:?bundle} ref=${2:?ref}
export DOTNET_ROOT=$HOME/.dotnet PATH=$HOME/.dotnet:$HOME/.dotnet/tools:$PATH DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
work=$HOME/LayerPeek
set -e
if [ -d "$work/.git" ]; then
    git -C "$work" fetch --quiet "$bundle" "+$ref:refs/remotes/bundle/$ref"
    git -C "$work" checkout --quiet --force --detach "refs/remotes/bundle/$ref"
else
    git clone --quiet --branch "$ref" "$bundle" "$work"
fi
set +e
cd "$work"
echo "commit: $(git log -1 --oneline)"

seconds() { echo $(( $(date +%s) - $1 )); }
t=$(date +%s)
dotnet build
code=$?
echo "build: $(seconds "$t") s, exit $code"
[ "$code" -eq 0 ] || exit "$code"

t=$(date +%s)
dotnet test --no-build --no-progress --filter-not-trait "Category=AllocationSensitive"
tests=$?
echo "test: $(seconds "$t") s, exit $tests"

t=$(date +%s)
dotnet test --no-build --no-progress --filter-trait "Category=AllocationSensitive"
allocation=$?
echo "allocation tests: $(seconds "$t") s, exit $allocation"

[ "$tests" -ne 0 ] && exit "$tests"
exit "$allocation"
