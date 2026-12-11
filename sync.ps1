param(
    [string]$Message = "sync: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
    [switch]$PullOnly
)

$ErrorActionPreference = 'Stop'

# Git outputs UTF-8. Force PowerShell to decode it as UTF-8 so Chinese
# folder/file names are not garbled on Windows PowerShell 5.1.
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

function Invoke-Git {
    param([string[]]$GitArgs)

    & git @GitArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Git command failed: git $($GitArgs -join ' ')"
    }
}

function Show-StagedChanges {
    $lines = & git -c core.quotepath=false diff --cached --name-status
    foreach ($line in $lines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $parts = $line -split "`t"
        $code = $parts[0]
        $label = switch -Regex ($code) {
            '^A' { '新增'; break }
            '^M' { '修改'; break }
            '^D' { '删除'; break }
            '^R' { '重命名'; break }
            '^C' { '复制'; break }
            default { $code }
        }
        if ($parts.Count -ge 3) {
            $path = "$($parts[1]) -> $($parts[2])"
        } else {
            $path = $parts[1]
        }
        Write-Host "  $label：$path"
    }
}

function Show-WorkingTreeChanges {
    $lines = & git -c core.quotepath=false -c status.relativePaths=false status --short --untracked-files=all
    if (-not $lines) {
        Write-Host '  （没有本地改动）'
        return
    }
    foreach ($line in $lines) {
        if ($line.Length -lt 4) { continue }
        $code = $line.Substring(0, 2)
        $path = $line.Substring(3)
        $label = if ($code -eq '??') { '新增' }
            elseif ($code -match 'U' -or $code -eq 'AA' -or $code -eq 'DD') { '冲突' }
            elseif ($code -match 'D') { '删除' }
            elseif ($code -match 'R') { '重命名' }
            elseif ($code -match 'A') { '新增' }
            elseif ($code -match 'M') { '修改' }
            else { $code.Trim() }
        Write-Host "  $label：$path"
    }
}

try {
    # Make sure we are inside a Git repository.
    # Do not capture the repo path from Git output and Set-Location to it:
    # on Windows PowerShell 5.1 a Chinese path can be decoded incorrectly
    # and then "not found". Git commands work from any folder in the repo,
    # and git add -A stages changes for the whole working tree.
    $insideRepo = (& git rev-parse --is-inside-work-tree 2>$null)
    if ($LASTEXITCODE -ne 0 -or $insideRepo -ne 'true') {
        throw 'Current folder is not inside a Git repository.'
    }

    $branch = (& git branch --show-current).Trim()
    if ([string]::IsNullOrWhiteSpace($branch)) {
        throw 'Detached HEAD state. Switch to a branch first, for example: git switch main'
    }

    & git remote get-url origin > $null
    if ($LASTEXITCODE -ne 0) {
        throw 'No remote named origin. Check with: git remote -v'
    }

    Write-Host "Folder:     $((Get-Location).Path)"
    Write-Host "Branch:     $branch"
    Write-Host ''

    # 1. Pull remote updates first.
    # --rebase keeps history linear; --autostash temporarily stashes
    # uncommitted local changes and reapplies them after the pull.
    & git ls-remote --exit-code --heads origin $branch > $null
    $remoteBranchExists = ($LASTEXITCODE -eq 0)

    if ($remoteBranchExists) {
        Write-Host '==> Pulling remote updates...'
        Invoke-Git @('pull', '--rebase', '--autostash', 'origin', $branch)
    } else {
        Write-Host '==> Remote branch does not exist yet, skipping pull.'
    }

    if ($PullOnly) {
        Write-Host ''
        Write-Host 'Pull only done. Local changes detected:'
        Show-WorkingTreeChanges
        return
    }

    # 2. Stage all local changes (respecting .gitignore) and commit if needed.
    Write-Host '==> Checking local changes...'
    Invoke-Git @('add', '-A')

    & git diff --cached --quiet
    $hasStagedChanges = ($LASTEXITCODE -eq 1)

    if ($hasStagedChanges) {
        Write-Host '==> Detected changes:'
        Show-StagedChanges
        Write-Host '==> Committing local changes...'
        Invoke-Git @('commit', '-m', $Message)
    } else {
        Write-Host '==> No local changes to commit.'
    }

    # 3. Push to GitHub. -u sets the upstream on the first push.
    Write-Host '==> Pushing to GitHub...'
    Invoke-Git @('push', '-u', 'origin', $branch)

    Write-Host ''
    Write-Host 'Done. Current status:'
    Invoke-Git @('status', '--short', '--branch')
}
catch {
    Write-Host ''
    Write-Host "Sync stopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Nothing was pushed after the failed step.'
    Write-Host 'If Git reports a conflict, resolve the files, then run:'
    Write-Host '  git add -A'
    Write-Host '  git rebase --continue'
    Write-Host 'Or cancel the rebase with: git rebase --abort'
    exit 1
}
