# Releases an update: checks, tests, raises the version, builds, seals, then (only after you type
# PUBLISH) pushes the version and creates the GitHub release. Anything that fails before that puts
# the version back and publishes nothing. Run it with tools\publish_update.bat.
#   -Check         only checks and a test build; changes and publishes nothing
#   -Godot <path>  use this Godot 4.8 instead of looking for one
# The seal needs a private key the game trusts (see README "Releasing an update"). This script only
# checks that the key file is there; tools/make_release.gd is what uses it.
param([switch]$Check, [string]$Godot = "")

$ErrorActionPreference = "Stop"
$Repo = "jakeOHGEE/Terrible_Fighter"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Out = Join-Path $Root "build\release"
$Info = "updater/BuildInfo.gd"
$script:Problems = 0

function Show-Result([bool]$Ok, [string]$Good, [string]$Bad) {
    if ($Ok) { Write-Host "  OK    $Good" -ForegroundColor Green }
    else { Write-Host "  STOP  $Bad" -ForegroundColor Yellow; $script:Problems++ }
}

function Invoke-Git { & git -C $Root @args; if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed" } }

# Godot is a windowed program, so wait for it and collect what it prints.
function Invoke-Godot([string[]]$GodotArgs) {
    $log = Join-Path $env:TEMP ("tf_release_{0}.log" -f [guid]::NewGuid().ToString("N"))
    $quoted = (@("--headless", "--path", $Root) + $GodotArgs | ForEach-Object { '"' + $_ + '"' }) -join " "
    $p = Start-Process -FilePath $Godot -ArgumentList $quoted -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $p.Handle # keeps the exit code readable
    if (-not $p.WaitForExit(600000)) { $p.Kill(); throw "Godot took over 10 minutes" }
    $text = @(Get-Content $log) + @(Get-Content "$log.err")
    Remove-Item $log, "$log.err" -ErrorAction SilentlyContinue
    return @{ Code = $p.ExitCode; Text = $text }
}

function Get-Version {
    $m = Select-String -Path (Join-Path $Root $Info) -Pattern '^const VERSION.*"(v\d+\.\d+\.\d+)"'
    if (-not $m) { throw "Can't read the version in $Info" }
    return $m.Matches[0].Groups[1].Value
}

function Build-Update([string]$Dir) {
    New-Item -ItemType Directory -Force $Dir | Out-Null
    $r = Invoke-Godot @("--export-pack", "Windows Desktop", (Join-Path $Dir "game.pck"))
    if ($r.Code -ne 0 -or -not (Test-Path (Join-Path $Dir "game.pck"))) { throw "Building game.pck failed:`n$($r.Text | Select-Object -Last 8 | Out-String)" }
    $exe = Join-Path $Dir "StandUpFighter.exe"
    $r = Invoke-Godot @("--export-release", "Windows Desktop", $exe)
    if ($r.Code -ne 0 -or -not (Test-Path $exe)) { throw "Building the full game failed (export templates missing?):`n$($r.Text | Select-Object -Last 8 | Out-String)" }
    Compress-Archive -Path $exe -DestinationPath (Join-Path $Dir "StandUpFighter-windows.zip") -Force
    Remove-Item $exe
}

try {
    Write-Host "`nChecking..."
    if ($Godot -eq "") {
        $Godot = @(
            "$env:TF_GODOT",
            "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
            "C:\Users\xxsna\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
        ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    }
    $haveGodot = [bool]$Godot -and (Test-Path $Godot)
    $gv = if ($haveGodot) { "$((Invoke-Godot @('--version')).Text | Select-Object -First 1)" } else { "" }
    Show-Result ($gv -like "4.8.*") "Godot $gv" "Godot 4.8 not found. Set TF_GODOT to its path, or use -Godot."

    $branch = "$(Invoke-Git branch --show-current)"
    Show-Result ($branch -eq "main") "on main" "this folder is on '$branch'. Releases are made from main."
    Show-Result (-not (Invoke-Git status --porcelain)) "no unsaved changes" "there are changes that aren't committed."
    Invoke-Git fetch --quiet origin main
    Show-Result ("$(Invoke-Git rev-parse HEAD)" -eq "$(Invoke-Git rev-parse origin/main)") "same as main on GitHub" "not the same as main on GitHub. Pull (or push) first."

    $canPush = ""
    if (Get-Command gh -ErrorAction SilentlyContinue) { $canPush = "$(& gh api "repos/$Repo" --jq .permissions.push)" }
    Show-Result ($canPush -eq "true") "GitHub account can publish releases" "not signed in to GitHub with access to $Repo (run: gh auth login)."

    # TF_KEY_DIR, else your own folder outside OneDrive, else make_keys.gd's usual place.
    $keyDir = @($env:TF_KEY_DIR, (Join-Path $env:USERPROFILE "TerribleFighter-key")) |
        Where-Object { $_ -and (Test-Path (Join-Path $_ "private.key")) } | Select-Object -First 1
    if (-not $keyDir) { $keyDir = Join-Path $env:USERPROFILE "OneDrive\Documents\key" }
    $env:TF_KEY_DIR = $keyDir # make_release.gd reads this
    Show-Result (Test-Path (Join-Path $keyDir "private.key")) "signing key found" "no signing key at $keyDir\private.key. Without one players' games refuse the update. See README."

    if ($haveGodot) {
        $null = Invoke-Godot @("--import")
        $t = Invoke-Godot @("-s", "res://test/run_sim_tests.gd")
        $sum = "$($t.Text | Where-Object { $_ -match 'sim tests passed' } | Select-Object -Last 1)"
        Show-Result ($t.Code -eq 0 -and $sum -ne "") $sum "the fight tests fail: $sum"
        $t = Invoke-Godot @("-s", "res://test/check_update_keys.gd")
        $bad = ($t.Text | Where-Object { $_ -match '^\s*FAIL' }) -join "; "
        Show-Result ($t.Code -eq 0) "update checks passed" "the update checks fail: $bad"
    }

    if ($Check) {
        if ($haveGodot) {
            $tmp = Join-Path $env:TEMP ("tf_check_{0}" -f [guid]::NewGuid().ToString("N"))
            try {
                Build-Update $tmp
                Show-Result $true "test build works (update and full game)" ""
            } catch { Show-Result $false "" "$_" }
            finally { if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force } }
        }
        Write-Host "`nCheck only: nothing was changed or published. Things to fix: $($script:Problems)"
        exit [int]($script:Problems -gt 0)
    }
    if ($script:Problems -gt 0) {
        Write-Host "`nFix the lines marked STOP, then run this again. Nothing was changed or published." -ForegroundColor Yellow
        exit 1
    }

    $old = Get-Version
    $pushed = $false
    try {
        if ((Invoke-Godot @("-s", "res://tools/bump_version.gd")).Code -ne 0) { throw "Couldn't raise the version" }
        $new = Get-Version
        Write-Host "`nBuilding $new (was $old)..."
        if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
        Build-Update $Out
        $r = Invoke-Godot @("-s", "res://tools/make_release.gd", "--", $Out)
        if ($r.Code -ne 0 -or -not (Test-Path (Join-Path $Out "latest.sig"))) { throw "Sealing failed:`n$($r.Text | Select-Object -Last 4 | Out-String)" }

        Write-Host "`nReady to publish $new to everyone who has the game:"
        Get-ChildItem $Out | ForEach-Object { Write-Host ("  {0}  ({1:N1} MB)" -f $_.Name, ($_.Length / 1MB)) }
        $notes = Read-Host "`nWhat's new, in one line (players see this on GitHub)"
        if ((Read-Host "Type PUBLISH to release it, or press Enter to cancel") -cne "PUBLISH") { throw "Cancelled" }

        Invoke-Git commit --quiet -m "Release $new" -- $Info
        & git -C $Root push --quiet origin HEAD:main
        if ($LASTEXITCODE -ne 0) {
            Invoke-Git reset --quiet --soft HEAD~1 # only undoes the version commit made just above
            throw "Couldn't push the version to main"
        }
        $pushed = $true
        $notesFile = Join-Path $env:TEMP "tf_release_notes.txt"
        [IO.File]::WriteAllText($notesFile, $notes)
        $files = Get-ChildItem $Out | ForEach-Object { $_.FullName }
        & gh release create $new @files --repo $Repo --target "$(Invoke-Git rev-parse HEAD)" --title $new --notes-file $notesFile --latest
        if ($LASTEXITCODE -ne 0) { throw "GitHub didn't accept the release. $new is on main but NOT published; upload the files in $Out by hand (README has the steps)" }
        Write-Host "`n$new is out. Players get it the next time they start the game." -ForegroundColor Green
    } catch {
        if (-not $pushed) {
            Invoke-Git restore --staged --worktree -- $Info
            Write-Host "`nNothing was published and the version is back to $old." -ForegroundColor Yellow
        }
        throw
    }
} catch {
    Write-Host "`n$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
