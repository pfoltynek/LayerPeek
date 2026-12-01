<#
.SYNOPSIS
    Pester tests of the test VM tool (T-280, docs/test-vms.md): the matrix, the steps of the shared layer with a stand-in
    provider (order, names, secrets never on a command line), the Incus provider with a stand-in incus program
    (T-281) and the pure parts of the Hyper-V provider (T-282). No VM, no hypervisor; runs on every OS (dotnet test, PesterScriptTests).
#>
BeforeAll {
    $script:Tool = $PSScriptRoot
    $script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path
    Import-Module (Join-Path $script:Tool 'TestVms.psm1') -Force
    Import-Module (Join-Path $script:Repo 'tools' 'VerifyTools.psm1') -Force
    $script:Matrix = Get-TestVmMatrix
    $env:LAYERPEEK_TEST_VMS_STATE = Join-Path $TestDrive 'state'

    # A provider that records its calls instead of running a hypervisor.
    function script:New-FakeProvider {
        param([string] $ExistingState, [int] $CommandExitCode = 0)
        New-Module -Name "FakeProvider$([guid]::NewGuid().ToString('N'))" -ArgumentList $ExistingState, $CommandExitCode -ScriptBlock {
            param($existing, $exitCode)
            $script:Calls = [System.Collections.Generic.List[object]]::new()
            function Record { param($Function, $Parameters) $script:Calls.Add([pscustomobject]@{ Function = $Function; Parameters = $Parameters }) }
            function Get-FakeCalls { $script:Calls }
            function Test-TestVmProviderPrerequisites { }
            function Get-TestVmInstanceState { param($Name) Record 'Get-TestVmInstanceState' $PSBoundParameters; if ($existing) { $existing } else { $null } }
            function New-TestVmInstance { param($Name, $Cell, $StateDirectory) Record 'New-TestVmInstance' $PSBoundParameters }
            function Start-TestVmInstance { param($Name, $StateDirectory) Record 'Start-TestVmInstance' $PSBoundParameters }
            function Stop-TestVmInstance { param($Name, $StateDirectory) Record 'Stop-TestVmInstance' $PSBoundParameters }
            function Wait-TestVmReady { param($Name, $StateDirectory) Record 'Wait-TestVmReady' $PSBoundParameters }
            function Invoke-TestVmCommand { param($Name, $User, $Arguments, $StateDirectory, $LogPath) Record 'Invoke-TestVmCommand' $PSBoundParameters; if (@($Arguments) -match 'build-and-test') { $exitCode } else { 0 } }
            function Copy-TestVmFile {
                param($Name, $Path, $Destination, $Mode, $Owner, $StateDirectory)
                $copy = @{} + $PSBoundParameters
                $copy.Existed = Test-Path -LiteralPath $Path
                Record 'Copy-TestVmFile' $copy
            }
            function Receive-TestVmFile { param($Name, $Path, $Destination, $StateDirectory) Record 'Receive-TestVmFile' $PSBoundParameters }
            function Checkpoint-TestVmInstance { param($Name, $Snapshot, $StateDirectory) Record 'Checkpoint-TestVmInstance' $PSBoundParameters }
            function Restore-TestVmInstance { param($Name, $Snapshot, $StateDirectory) Record 'Restore-TestVmInstance' $PSBoundParameters }
            function Show-TestVmConsole { param($Name, $StateDirectory) Record 'Show-TestVmConsole' $PSBoundParameters }
            function Remove-TestVmInstance { param($Name, $StateDirectory) Record 'Remove-TestVmInstance' $PSBoundParameters }
            Export-ModuleMember -Function *
        }
    }
}

AfterAll {
    Remove-Item Env:LAYERPEEK_TEST_VMS_STATE -ErrorAction SilentlyContinue
}

Describe 'matrix.json' {
    It 'has the rows M1 to M5 of T-270, each with GNOME and KDE and a Wayland session' {
        @($script:Matrix.rows.row) | Should -Be @('M1', 'M2', 'M3', 'M4', 'M5')
        foreach ($row in $script:Matrix.rows) {
            @($row.desktops.Keys | Sort-Object) | Should -Be @('gnome', 'kde')
            foreach ($desktop in $row.desktops.Values) { $desktop.sessions['wayland'] | Should -Not -BeNullOrEmpty }
        }
    }

    It 'matches the rows of the table in T-270' {
        $task = Get-ChildItem (Join-Path $script:Repo 'tasks') -Recurse -Filter 'T-270-*.md' | Select-Object -First 1
        $table = Get-Content -Raw -LiteralPath $task.FullName
        foreach ($row in $script:Matrix.rows) { $table | Should -Match "\|\s*$($row.row)\s*\|" }
    }

    It 'gives each row the Incus image that linux-verify.ps1 recognizes as that row (<row>)' -ForEach @(
        @{ row = 'M1' }, @{ row = 'M2' }, @{ row = 'M3' }, @{ row = 'M4' }, @{ row = 'M5' }
    ) {
        $entry = $script:Matrix.rows | Where-Object row -eq $row
        $parts = $entry.incus -split '/'
        $osRelease = switch ($parts[0]) {
            'ubuntu' { [ordered]@{ ID = 'ubuntu'; VERSION_ID = $parts[1]; PRETTY_NAME = "Ubuntu $($parts[1])" } }
            'debian' { [ordered]@{ ID = 'debian'; VERSION_ID = $parts[1]; PRETTY_NAME = "Debian $($parts[1])" } }
            'archlinux' { [ordered]@{ ID = 'arch'; PRETTY_NAME = 'Arch Linux' } }
            default { throw "unknown image $($entry.incus)" }
        }
        (Get-VerifyLinuxMatrixRow -OsRelease $osRelease -Desktop 'GNOME' -Session 'wayland').Row | Should -Be $row
    }

    It 'has a checksum file next to every cloud image and only sha256 or sha512' {
        foreach ($row in $script:Matrix.rows) {
            foreach ($image in @($row.cloudImage.x64, $row.cloudImage.arm64) | Where-Object { $_ }) {
                $image.url | Should -Match '^https://'
                $image.checksums | Should -Match '^https://'
                $image.checksumType | Should -BeIn 'sha256', 'sha512'
            }
        }
    }
}

Describe 'Cells and names' {
    It 'names the VM after the row and desktop' {
        (Get-TestVmCell -Matrix $script:Matrix -Row m1 -Desktop kde).Name | Should -Be 'layerpeek-m1-kde'
        (Get-TestVmCell -Matrix $script:Matrix -Row M4 -Desktop gnome -Session x11).SessionName | Should -Be 'gnome-xorg'
    }

    It 'refuses a session the distribution does not have, naming the sessions it has' {
        { Get-TestVmCell -Matrix $script:Matrix -Row M2 -Desktop gnome -Session x11 } | Should -Throw '*no x11 session*wayland*'
        { Get-TestVmCell -Matrix $script:Matrix -Row M5 -Desktop kde -Session x11 } | Should -Throw '*no x11 session*'
        { Get-TestVmCell -Matrix $script:Matrix -Row M9 -Desktop kde } | Should -Throw '*No row M9*'
    }

    It 'lists every cell once, Wayland first' {
        $cells = @(Get-TestVmCells -Matrix $script:Matrix)
        $cells.Count | Should -Be 16
        ($cells | Where-Object Name -eq 'layerpeek-m1-gnome')[0].Session | Should -Be 'wayland'
    }

    It 'has the Windows guest W1 without a desktop, and needs a desktop for the Linux rows' {
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row w1
        $cell.IsWindows | Should -BeTrue
        $cell.Name | Should -Be 'layerpeek-w1'
        $cell.ImageName | Should -Be 'Windows 11 Pro'
        $cell.DiskGiB | Should -BeGreaterOrEqual 80
        (Get-TestVmCell -Matrix $script:Matrix -Row M1 -Desktop kde).IsWindows | Should -BeFalse
        { Get-TestVmCell -Matrix $script:Matrix -Row M1 } | Should -Throw '*needs -Desktop*'
    }

    It 'takes the defaults of the matrix (10 GiB: 6 GiB ran out of memory in dotnet test, T-276)' {
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row M1 -Desktop gnome
        $cell.MemoryGiB | Should -BeGreaterOrEqual 10
        $cell.User | Should -Be 'tester'
    }
}

Describe 'Secrets' {
    It 'writes a random secret readable by the user only and keeps an existing one' {
        $path = Join-Path $TestDrive 'secret'
        New-TestVmSecretFile -Path $path | Should -Be $path
        $first = Get-Content -Raw -LiteralPath $path
        $first.Trim() | Should -MatchExactly '^[bcdefghijklnoprstuvx]{20}$'
        New-TestVmSecretFile -Path $path | Out-Null
        Get-Content -Raw -LiteralPath $path | Should -Be $first
        if (-not $IsWindows) { [System.IO.File]::GetUnixFileMode($path) | Should -Be ([System.IO.UnixFileMode] 'UserRead, UserWrite') }
    }

    It 'keeps the state folder private' -Skip:$IsWindows {
        $directory = Get-TestVmStateDirectory -Name 'layerpeek-m1-gnome'
        $directory | Should -BeLike "$env:LAYERPEEK_TEST_VMS_STATE*"
        [System.IO.File]::GetUnixFileMode($directory) | Should -Be ([System.IO.UnixFileMode] 'UserRead, UserWrite, UserExecute')
    }
}

Describe 'create with a stand-in provider' {
    BeforeAll {
        $script:Provider = New-FakeProvider
        $script:Cell = Get-TestVmCell -Matrix $script:Matrix -Row M4 -Desktop kde -Session x11
        Mock -ModuleName TestVms Write-Host { }
        New-TestVm -Provider (Import-TestVmProvider -Module $script:Provider) -Cell $script:Cell -WithChrome
        $script:Calls = @(& $script:Provider { Get-FakeCalls })
        $script:Password = (Get-Content -Raw -LiteralPath (Join-Path (Get-TestVmStateDirectory -Name 'layerpeek-m4-kde') 'password')).Trim()
    }

    It 'runs the steps in order and ends with the snapshot provisioned' {
        $steps = @($script:Calls.Function | Where-Object { $_ -ne 'Get-TestVmInstanceState' })
        $steps[0..2] | Should -Be @('New-TestVmInstance', 'Start-TestVmInstance', 'Wait-TestVmReady')
        $steps[-1] | Should -Be 'Checkpoint-TestVmInstance'
        $script:Calls[-1].Parameters.Snapshot | Should -Be 'provisioned'
        $stop = [array]::IndexOf($steps, 'Stop-TestVmInstance')
        $stop | Should -BeGreaterThan ([array]::IndexOf($steps, 'Invoke-TestVmCommand'))
    }

    It 'provisions the desktop and session of the cell with the SDK of global.json' {
        $provision = $script:Calls | Where-Object { $_.Function -eq 'Invoke-TestVmCommand' -and $_.Parameters.Arguments -contains '/opt/test-vms/provision.sh' }
        $arguments = @($provision.Parameters.Arguments)
        $provision.Parameters.User | Should -Be 'root'
        $arguments | Should -Contain 'kde'
        $arguments[[array]::IndexOf($arguments, '--session') + 1] | Should -Be 'x11'
        $arguments[[array]::IndexOf($arguments, '--sdk') + 1] | Should -Be (Get-TestVmSdkVersion)
        $arguments | Should -Contain '--with-chrome'
        $provision.Parameters.LogPath | Should -BeLike '*provision.log'
    }

    It 'passes the password as a root-only file, never as an argument' {
        $script:Password | Should -Not -BeNullOrEmpty
        $copy = $script:Calls | Where-Object { $_.Function -eq 'Copy-TestVmFile' -and $_.Parameters.Destination -eq '/root/test-vm-password' }
        $copy.Parameters.Mode | Should -Be '0600'
        $copy.Parameters.Owner | Should -Be 'root'
        foreach ($call in $script:Calls) {
            foreach ($value in $call.Parameters.Values) { "$(@($value) -join ' ')" | Should -Not -Match ([regex]::Escape($script:Password)) }
        }
    }

    It 'copies the guest scripts executable into /opt/test-vms' {
        $copies = @($script:Calls | Where-Object { $_.Function -eq 'Copy-TestVmFile' -and $_.Parameters.Destination -like '/opt/test-vms/*' })
        @($copies.Parameters.Destination | Sort-Object) | Should -Be @('/opt/test-vms/build-and-test.sh', '/opt/test-vms/provision.sh', '/opt/test-vms/run-in-session.sh')
        $copies | ForEach-Object { $_.Parameters.Mode | Should -Be '0755' }
    }

    It 'refuses to create a VM that exists' {
        $existing = Import-TestVmProvider -Module (New-FakeProvider -ExistingState 'Running')
        { New-TestVm -Provider $existing -Cell $script:Cell } | Should -Throw '*already exists*'
    }

    It 'refuses a provider that lacks a function of the interface' {
        $partial = New-Module -Name "Partial$([guid]::NewGuid().ToString('N'))" -ScriptBlock { function New-TestVmInstance { } }
        { Import-TestVmProvider -Module $partial } | Should -Throw '*lacks*Start-TestVmInstance*'
    }
}

Describe 'build with a stand-in provider' {
    BeforeAll {
        Mock -ModuleName TestVms Write-Host { }
        $script:Git = Join-Path $TestDrive 'repo'
        $null = New-Item -ItemType Directory -Path $script:Git
        & git -C $script:Git init -q -b main
        & git -C $script:Git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m first
    }

    It 'copies a bundle of the ref for the test user, runs build-and-test.sh as that user and removes the local bundle' {
        $provider = New-FakeProvider -CommandExitCode 0
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row M1 -Desktop gnome
        InModuleScope TestVms -Parameters @{ Git = $script:Git } { param($Git) $script:Repo = $Git }
        try {
            Invoke-TestVmBuild -Provider (Import-TestVmProvider -Module $provider) -Cell $cell -Ref main | Should -Be 0
        }
        finally { InModuleScope TestVms -Parameters @{ Repo = $script:Repo } { param($Repo) $script:Repo = $Repo } }
        $calls = @(& $provider { Get-FakeCalls })
        $bundle = $calls | Where-Object { $_.Function -eq 'Copy-TestVmFile' -and $_.Parameters.Destination -eq '/home/tester/layerpeek.bundle' }
        $bundle.Parameters.Owner | Should -Be 'tester'
        $bundle.Parameters.Existed | Should -BeTrue
        Test-Path -LiteralPath $bundle.Parameters.Path | Should -BeFalse
        $run = $calls | Where-Object { $_.Function -eq 'Invoke-TestVmCommand' } | Select-Object -Last 1
        $run.Parameters.User | Should -Be 'tester'
        @($run.Parameters.Arguments) | Should -Be @('bash', '/opt/test-vms/build-and-test.sh', '/home/tester/layerpeek.bundle', 'main')
    }

    It 'returns the exit code of the tests' {
        $provider = New-FakeProvider -CommandExitCode 2
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row M1 -Desktop gnome
        InModuleScope TestVms -Parameters @{ Git = $script:Git } { param($Git) $script:Repo = $Git }
        try {
            Invoke-TestVmBuild -Provider (Import-TestVmProvider -Module $provider) -Cell $cell -Ref main | Should -Be 2
        }
        finally { InModuleScope TestVms -Parameters @{ Repo = $script:Repo } { param($Repo) $script:Repo = $Repo } }
    }

    It 'refuses a ref that does not exist' {
        { New-TestVmBundle -Ref 'no-such-branch' -Path (Join-Path $TestDrive 'x.bundle') -Repository $script:Git } | Should -Throw '*No commit*'
    }
}

Describe 'Shell quoting (ssh command lines)' {
    It 'quotes <value> as <expected>' -ForEach @(
        @{ value = 'plain/path-1.sh'; expected = 'plain/path-1.sh' }
        @{ value = 'with space'; expected = "'with space'" }
        @{ value = "it's"; expected = "'it'\''s'" }
        @{ value = '$(rm -rf /)'; expected = "'`$(rm -rf /)'" }
        @{ value = ''; expected = "''" }
    ) {
        ConvertTo-TestVmShellArgument -Argument $value | Should -Be $expected
    }
}

Describe 'Windows guest (T-284, parts without a VM)' {
    It 'fills the seed: every placeholder, the password only in autounattend.xml and escaped for XML' {
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row W1
        $password = Join-Path $TestDrive 'password'
        Set-Content -LiteralPath $password -Value 'bcdef<&>ghij'
        $key = Join-Path $TestDrive 'id.pub'
        Set-Content -LiteralPath $key -Value 'ssh-ed25519 AAAA test'
        $seed = New-TestVmWindowsSeed -Directory (Join-Path $TestDrive 'seed') -Cell $cell -Language 'en-US' -PasswordPath $password -PublicKeyPath $key
        $xml = Get-Content -Raw -LiteralPath (Join-Path $seed 'autounattend.xml')
        $xml | Should -Not -Match '@[A-Z]+@'
        $document = [xml] $xml
        $document.OuterXml | Should -Match 'bcdef&lt;&amp;&gt;ghij'
        $xml | Should -Match '<ComputerName>layerpeek-w1</ComputerName>'
        $xml | Should -Match 'VK7JG-NPHTM-C97JM-9MPGT-3V66T'
        $xml | Should -Match '<UILanguage>en-US</UILanguage>'
        foreach ($file in Get-ChildItem -LiteralPath $seed -Exclude 'autounattend.xml') {
            Get-Content -Raw -LiteralPath $file.FullName | Should -Not -Match 'bcdef'
        }
        (Get-Content -Raw (Join-Path $seed 'seed.json') | ConvertFrom-Json).sdk | Should -Be (Get-TestVmSdkVersion)
        Get-Content -Raw (Join-Path $seed 'authorized_keys') | Should -Match 'ssh-ed25519 AAAA test'
        Test-Path (Join-Path $seed 'provision.ps1') | Should -BeTrue
    }

    It 'cuts the computer name to the 15 characters of NetBIOS' {
        $cell = [pscustomobject]@{ Name = 'layerpeek-w1-with-a-long-name'; ImageName = 'Windows 11 Pro'; GenericKey = 'K'; User = 'tester' }
        $password = Join-Path $TestDrive 'password2'
        Set-Content -LiteralPath $password -Value 'x'
        $seed = New-TestVmWindowsSeed -Directory (Join-Path $TestDrive 'seed2') -Cell $cell -Language 'en-US' -PasswordPath $password -PublicKeyPath $password
        Get-Content -Raw (Join-Path $seed 'autounattend.xml') | Should -Match '<ComputerName>layerpeek-w1-wi</ComputerName>'
    }

    It 'encodes a script for -EncodedCommand (UTF-16LE base64)' {
        $encoded = ConvertTo-TestVmEncodedCommand -Script "Get-Content 'C:\a b.txt'; `"x`""
        [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded)) | Should -Be "Get-Content 'C:\a b.txt'; `"x`""
    }

    It 'lists W1 with the Linux cells' {
        $provider = New-FakeProvider
        $row = @(Get-TestVmList -Provider $provider -Matrix $script:Matrix) | Where-Object Vm -eq 'layerpeek-w1'
        $row.Cell | Should -Be 'W1'
        $row.State | Should -Be '-'
    }

    It 'refuses a Windows guest on a provider without Windows functions' {
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row W1
        { New-TestVmWindows -Provider (New-FakeProvider) -Cell $cell -Iso 'x.iso' -VirtioIso 'v.iso' } | Should -Throw '*has no Windows guests*'
    }
}

Describe 'Free space' {
    It 'reports too little free space for a VM, with what to do' {
        Get-TestVmFreeSpaceProblem -FreeBytes (40GB) -Where 'on the drive of C:\state' | Should -BeNullOrEmpty
        $problem = Get-TestVmFreeSpaceProblem -FreeBytes (12.5GB) -RequiredGiB 38 -Where 'on the drive of C:\state' -Hint 'or move it'
        $problem | Should -Be 'Only 12.5 GiB free on the drive of C:\state; a VM needs about 38 GiB (delete VMs that are not needed: test-vms.ps1 delete; or move it).'
    }
}

Describe 'Incus provider with a stand-in incus' {
    BeforeAll {
        $script:IncusLog = Join-Path $TestDrive 'incus.log'
        $fake = Join-Path $TestDrive 'incus.ps1'
        Set-Content -LiteralPath $fake -Value @"
`$line = `$args -join ' '
Add-Content -LiteralPath '$($script:IncusLog)' -Value `$line
if (`$line -like '* id -u *') { '1002' }
if (`$line -like '* id -g *') { '1003' }
if (`$line -eq 'profile device get default root pool') { 'pool1' }
if (`$line -eq 'config device get vm eth0 network') { 'incusbr0' }
if (`$line -eq 'config get vm volatile.eth0.hwaddr') { '10:66:6a:aa:bb:cc' }
if (`$line -eq 'network list-leases incusbr0 --format csv') { 'other,10:66:6a:00:00:01,10.0.0.5,DYNAMIC,'; 'vm,10:66:6A:AA:BB:CC,fd42::1,DYNAMIC,'; 'vm,10:66:6A:AA:BB:CC,10.0.0.9,DYNAMIC,' }
if (`$line -eq 'storage info pool1 --bytes') { 'info:'; '  space used: "' + `$env:FAKE_INCUS_USED + '"'; '  total space: "' + (100GB) + '"' }
exit 0
"@
        $env:LAYERPEEK_INCUS = $fake
        $script:Incus = Import-TestVmProvider -Name Incus
    }
    AfterAll { Remove-Item Env:LAYERPEEK_INCUS, Env:FAKE_INCUS_USED -ErrorAction SilentlyContinue }
    BeforeEach { Remove-Item -LiteralPath $script:IncusLog -ErrorAction SilentlyContinue; $env:FAKE_INCUS_USED = [string] (10GB) }

    It 'finds the IPv4 address of a Windows guest in the DHCP leases by its MAC address' {
        Invoke-TestVmProviderFunction -Provider $script:Incus -Function Get-TestVmAddress -Parameters @{ Name = 'vm' } | Should -Be '10.0.0.9'
    }

    It 'creates no VM when the storage pool has less than 30 GiB free, and check reports it' {
        $env:FAKE_INCUS_USED = [string] (80GB)
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row M1 -Desktop gnome
        Mock -ModuleName Incus Write-TestVmStep { }
        { Invoke-TestVmProviderFunction -Provider $script:Incus -Function New-TestVmInstance -Parameters @{ Name = $cell.Name; Cell = $cell } } |
            Should -Throw 'Only 20 GiB free in the Incus storage pool pool1; a VM needs about 30 GiB*'
        @(Get-Content -LiteralPath $script:IncusLog) -like 'init *' | Should -BeNullOrEmpty
        @(Invoke-TestVmProviderFunction -Provider $script:Incus -Function Test-TestVmProviderPrerequisites) -match 'Only 20 GiB free' | Should -Not -BeNullOrEmpty
    }

    It 'runs commands of the test user in their own systemd unit with the ids from the VM' {
        Invoke-TestVmProviderFunction -Provider $script:Incus -Function Invoke-TestVmCommand -Parameters @{
            Name = 'layerpeek-m1-gnome'; User = 'tester'; Arguments = @('bash', '/opt/test-vms/build-and-test.sh', 'b', 'main')
        } | Select-Object -Last 1 | Should -Be 0
        $last = @(Get-Content -LiteralPath $script:IncusLog)[-1]
        $last | Should -Be 'exec layerpeek-m1-gnome -- systemd-run --wait --pipe --collect --quiet --uid=1002 --gid=1003 --working-directory=/home/tester -- bash /opt/test-vms/build-and-test.sh b main'
    }

    It 'runs root commands in a systemd unit without ids' {
        $null = Invoke-TestVmProviderFunction -Provider $script:Incus -Function Invoke-TestVmCommand -Parameters @{ Name = 'vm'; User = 'root'; Arguments = @('mkdir', '-p', '/opt/test-vms') }
        @(Get-Content -LiteralPath $script:IncusLog)[-1] | Should -Be 'exec vm -- systemd-run --wait --pipe --collect --quiet -- mkdir -p /opt/test-vms'
    }

    It 'pushes files with mode and owner' {
        Invoke-TestVmProviderFunction -Provider $script:Incus -Function Copy-TestVmFile -Parameters @{ Name = 'vm'; Path = 'local.bundle'; Destination = '/home/tester/layerpeek.bundle'; Mode = '0644'; Owner = 'tester' }
        @(Get-Content -LiteralPath $script:IncusLog)[-1] | Should -Be 'file push --create-dirs --mode 0644 --uid 1002 --gid 1003 local.bundle vm/home/tester/layerpeek.bundle'
    }

    It 'creates the VM from the image of the row with the defaults of the matrix' {
        $cell = Get-TestVmCell -Matrix $script:Matrix -Row M5 -Desktop kde
        Mock -ModuleName Incus Write-TestVmStep { }
        Invoke-TestVmProviderFunction -Provider $script:Incus -Function New-TestVmInstance -Parameters @{ Name = $cell.Name; Cell = $cell }
        @(Get-Content -LiteralPath $script:IncusLog)[-1] | Should -Be 'init images:archlinux/cloud layerpeek-m5-kde --vm -c limits.cpu=4 -c limits.memory=10GiB -c security.secureboot=false -d root,size=40GiB'
    }
}

Describe 'Hyper-V provider (parts without Hyper-V)' {
    BeforeAll {
        $script:HyperV = Import-Module (Join-Path $script:Tool 'providers' 'HyperV.psm1') -Force -PassThru
    }

    It 'finds the checksum of <name> in the format of its distribution' -ForEach @(
        @{ name = 'noble-server-cloudimg-amd64.img'; text = "$('a' * 64) *noble-server-cloudimg-amd64.img`n$('b' * 64) *noble-server-cloudimg-arm64.img" ; expected = 'A' * 64 }
        @{ name = 'debian-13-genericcloud-amd64.qcow2'; text = "$('c' * 128)  debian-13-genericcloud-amd64.qcow2"; expected = 'C' * 128 }
        @{ name = 'Arch-Linux-x86_64-cloudimg.qcow2'; text = "$('d' * 64)  Arch-Linux-x86_64-cloudimg.qcow2"; expected = 'D' * 64 }
        @{ name = 'x.img'; text = "SHA256 (x.img) = $('e' * 64)"; expected = 'E' * 64 }
    ) {
        & $script:HyperV { param($t, $n) Get-TestVmChecksum -Text $t -FileName $n } $text $name | Should -Be $expected
    }

    It 'measures the free space of the drive of a folder that does not exist yet' {
        & $script:HyperV { param($p) Get-TestVmFreeBytes -Path $p } (Join-Path $TestDrive 'not' 'yet') | Should -BeGreaterThan 0
    }

    It 'has no checksum for a file that is not listed' {
        & $script:HyperV { Get-TestVmChecksum -Text "$('a' * 64) *other.img" -FileName 'noble.img' } | Should -BeNullOrEmpty
    }

    It 'seeds an admin user with the public key and sudo, the KVP daemon and no password' {
        $data = & $script:HyperV { New-TestVmCloudInitData -Name 'layerpeek-m4-kde' -PublicKey "ssh-ed25519 AAAA test`n" -Family debian }
        $data.UserData | Should -BeLike '#cloud-config*'
        $data.UserData | Should -Match '- ssh-ed25519 AAAA test\n'
        $data.UserData | Should -Match 'NOPASSWD'
        $data.UserData | Should -Match 'lock_passwd: true'
        $data.UserData | Should -Match '- hyperv-daemons'
        $data.UserData | Should -Not -Match 'passwd:\s*\$'
        $data.MetaData | Should -Match 'local-hostname: layerpeek-m4-kde'
    }

    It 'lets the admin user log in on the console with a password, never over SSH' {
        $data = & $script:HyperV { New-TestVmCloudInitData -Name 'layerpeek-m1-gnome' -PublicKey 'ssh-ed25519 AAAA test' -Family ubuntu -Password "bcdefghijklnoprstuvx`n" }
        $data.UserData | Should -Match 'lock_passwd: false'
        $data.UserData | Should -Match '(?m)^chpasswd:\n  expire: false\n  users:\n    - name: layerpeek\n      password: bcdefghijklnoprstuvx\n      type: text$'
        $data.UserData | Should -Match 'ssh_pwauth: false'
    }

    It 'quotes a command for sudo systemd-run over ssh' {
        & $script:HyperV { ConvertTo-TestVmCommandLine -Arguments @('bash', '/opt/test-vms/build-and-test.sh', 'a b', "it's") } |
            Should -Be "bash /opt/test-vms/build-and-test.sh 'a b' 'it'\''s'"
    }

    It 'starts a command as a detached unit with its own log, not tied to the ssh session' {
        $line = & $script:HyperV { Get-TestVmUnitStartCommand -Unit 'layerpeek-1' -User 'tester' -Arguments @('bash', '/opt/test-vms/build-and-test.sh') }
        $line | Should -Match '--unit=layerpeek-1 .*-p RemainAfterExit=yes'
        $line | Should -Match 'StandardOutput=append:/var/lib/layerpeek-test-vms/layerpeek-1\.log'
        $line | Should -Match '--uid=\$\(id -u tester\)'
        $line | Should -Not -Match '--wait|--pipe'
        $line | Should -Match '-- bash /opt/test-vms/build-and-test\.sh$'
    }

    It 'reads a poll of a unit that is <state> as done=<done>, exit code <code>' -ForEach @(
        @{ state = 'running'; fields = 'running 0 0'; done = $false; code = $null }
        @{ state = 'exited (success)'; fields = 'exited 1 0'; done = $true; code = 0 }
        @{ state = 'failed'; fields = 'failed 1 3'; done = $true; code = 3 }
        @{ state = 'killed'; fields = 'failed 2 9'; done = $true; code = 137 }
        @{ state = 'gone'; fields = 'dead 0 0'; done = $true; code = 255 }
    ) {
        $poll = & $script:HyperV { param($f) ConvertFrom-TestVmUnitPoll -Output @('motd', "@@layerpeek 2 $f", 'a', 'b') } $fields
        $poll.Done | Should -Be $done
        $poll.ExitCode | Should -Be $code
        $poll.LineCount | Should -Be 2
        $poll.Lines | Should -Be @('a', 'b')
    }

    It 'has no poll without the header line' {
        & $script:HyperV { ConvertFrom-TestVmUnitPoll -Output @('kex_exchange_identification: Connection reset') } | Should -BeNullOrEmpty
    }

    It 'keeps polling through a dropped connection and copies the output to the log' {
        $script:Polls = [System.Collections.Generic.Queue[object]]::new()
        $script:Polls.Enqueue(@{ Code = 0; Output = @('@@layerpeek 1 running 0 0', 'line 1') })
        $script:Polls.Enqueue(@{ Code = 255; Output = @() })
        $script:Polls.Enqueue(@{ Code = 0; Output = @('@@layerpeek 2 exited 1 4', 'line 2', 'last') })
        Mock -ModuleName HyperV Invoke-TestVmSsh { 0 }
        Mock -ModuleName HyperV Get-TestVmTarget { 'layerpeek@192.0.2.10' }
        Mock -ModuleName HyperV Start-Sleep { }
        Mock -ModuleName HyperV Out-Host { }
        Mock -ModuleName HyperV ssh { $poll = $script:Polls.Dequeue(); $global:LASTEXITCODE = $poll.Code; $poll.Output }
        $log = Join-Path $TestDrive 'command.log'
        $code = & $script:HyperV { param($l) Invoke-TestVmCommand -Name 'vm' -User 'tester' -Arguments @('true') -StateDirectory $TestDrive -LogPath $l } $log
        $code | Should -Be 4
        Get-Content -LiteralPath $log | Should -Be @('line 1', 'line 2', 'last')
        Should -Invoke -ModuleName HyperV ssh -Times 3 -Exactly
        Should -Invoke -ModuleName HyperV Invoke-TestVmSsh -ParameterFilter { $CommandLine -like '*systemctl stop layerpeek-*' } -Times 1 -Exactly
    }
}
