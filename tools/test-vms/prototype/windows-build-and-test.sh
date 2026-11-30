#!/usr/bin/env bash
# Prototype (T-272, docs/test-vms.md): build and tests in the Windows test VM made by make-windows-vm.sh.
#   windows-build-and-test.sh NAME [REF]
# The tests run in the logged-on (auto logon) session of the test user through a scheduled task with an interactive
# token, not in the SSH session: a session from SSH key authentication has no Windows credential store ("A specified
# logon session does not exist"), which the credential tests and their assembly fixture need. Not elevated either:
# in the VM the elevated token of the task gets the same error 1312 from CredWrite/CredEnumerate, the limited one
# works (verified 2026-11-30). SSH only copies the
# bundle, starts the task and waits for its exit code.
set -euo pipefail
name=${1:?name} ref=${2:-$(git rev-parse --abbrev-ref HEAD)}
repo=$(cd "$(dirname "$0")/../../.." && pwd)
state=${XDG_STATE_HOME:-$HOME/.local/state}/LayerPeek/test-vms/$name
user=tester
ip=$(cat "$state/address")
ssh_opts=(-i "$state/id_ed25519" -o UserKnownHostsFile="$state/known_hosts" -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=60)
vm() { ssh "${ssh_opts[@]}" "$user@$ip" "$@"; }

work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
git -C "$repo" bundle create "$work/layerpeek.bundle" "$ref" 2>/dev/null
scp -q "${ssh_opts[@]}" "$work/layerpeek.bundle" "$repo/tools/test-vms/guest/windows/build-and-test.ps1" "$user@$ip:C:/Users/$user/"

vm "\$ErrorActionPreference = 'Stop'
Remove-Item C:\\Users\\$user\\build-and-test.exit, C:\\Users\\$user\\build-and-test.log -ErrorAction SilentlyContinue
# Start-Transcript, not *>: the output of dotnet goes to the host (Out-Host), which *> does not capture.
\$command = 'Start-Transcript -Path C:\\Users\\$user\\build-and-test.log | Out-Null; & C:\\Users\\$user\\build-and-test.ps1 -Bundle C:\\Users\\$user\\layerpeek.bundle -Ref $ref; \$code = \$LASTEXITCODE; Stop-Transcript | Out-Null; Set-Content C:\\Users\\$user\\build-and-test.exit \$code'
\$action = New-ScheduledTaskAction -Execute 'C:\\Program Files\\PowerShell\\7\\pwsh.exe' -Argument \"-NoProfile -ExecutionPolicy Bypass -Command \`\"\$command\`\"\"
\$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
\$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Hours 3)
Register-ScheduledTask -TaskName LayerPeekBuildAndTest -Action \$action -Principal \$principal -Settings \$settings -Force | Out-Null
Start-ScheduledTask -TaskName LayerPeekBuildAndTest"
echo "started in the session of $user; log in the VM: C:\\Users\\$user\\build-and-test.log"

for _ in $(seq 720); do
    code=$(vm "Get-Content C:\\Users\\$user\\build-and-test.exit -ErrorAction SilentlyContinue" 2>/dev/null | tr -d '\r' || true)
    [ -n "$code" ] && break
    sleep 15
done
vm "Get-Content C:\\Users\\$user\\build-and-test.log" 2>/dev/null | tr -d '\r' > "$state/build-and-test.log" || true
grep -E '^(build|test):|Warning\(s\)|Error\(s\)|^  (total|failed|succeeded|skipped|duration):' "$state/build-and-test.log" || true
echo "full log: $state/build-and-test.log"
[ -n "${code:-}" ] || { echo 'FAIL: no result after 3 hours' >&2; exit 1; }
exit "$code"
