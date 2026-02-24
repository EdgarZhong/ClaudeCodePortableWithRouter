<#
  Claude Code Green Uninstall
  Goals:
    - Remove green edition entry points (claude.cmd, ccr.cmd, cc.cmd)
    - Remove .claude junction
    - Restore .claude backup if exists
    - Clean up PATH if .local/bin is empty
#>

$ErrorActionPreference = 'Stop'

Write-Host '=== Claude Code Green Uninstall ==='

$UserLocalBin = Join-Path $env:USERPROFILE ".local\bin"
$UserDataLink = Join-Path $env:USERPROFILE ".claude"

# 1. Remove Entry Points
Write-Host "Removing entry points..."
$FilesToRemove = @("claude.cmd", "ccr.cmd", "cc.cmd", "claude.exe")
foreach ($file in $FilesToRemove) {
    $path = Join-Path $UserLocalBin $file
    if (Test-Path $path) {
        Remove-Item -Path $path -Force
        Write-Host "Removed: $path"
    }
}

# Remove old backups of claude.exe
Get-ChildItem -Path $UserLocalBin -Filter "claude.exe.*" | ForEach-Object {
    Remove-Item -Path $_.FullName -Force
    Write-Host "Removed backup: $($_.FullName)"
}

# 2. Restore .claude Directory
Write-Host "Checking .claude directory..."
if (Test-Path $UserDataLink) {
    $item = Get-Item $UserDataLink
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        Remove-Item -Path $UserDataLink -Force
        Write-Host "Removed junction: $UserDataLink"
    } else {
        Write-Warning "$UserDataLink is not a junction. Skipping removal to avoid data loss."
    }
}

# Find and restore backup
$ParentDir = Split-Path -Parent $UserDataLink
$Backups = Get-ChildItem -Path $ParentDir -Filter ".claude.bak.*" | Sort-Object LastWriteTime -Descending

if ($Backups.Count -gt 0) {
    $LatestBackup = $Backups[0]
    Write-Host "Found backup: $($LatestBackup.FullName)"
    
    if (-not (Test-Path $UserDataLink)) {
        Rename-Item -Path $LatestBackup.FullName -NewName ".claude"
        Write-Host "Restored backup to: $UserDataLink" -ForegroundColor Green
    } else {
        Write-Warning "Target .claude directory already exists. Cannot restore backup automatically."
        Write-Warning "Please manually verify content of $($LatestBackup.FullName)"
    }
} else {
    Write-Host "No backup found to restore."
}

# 3. Clean up PATH and .local/bin
Write-Host "Cleaning up environment..."

# Check if .local/bin is empty
if (Test-Path $UserLocalBin) {
    $RemainingFiles = Get-ChildItem -Path $UserLocalBin
    if ($RemainingFiles.Count -eq 0) {
        Write-Host "$UserLocalBin is empty. Removing directory and cleaning PATH..."
        Remove-Item -Path $UserLocalBin -Force
        
        # Remove from User PATH
        $UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
        if ($UserPath -like "*$UserLocalBin*") {
            $PathItems = $UserPath -split ";"
            $NewPathItems = $PathItems | Where-Object { $_ -ne $UserLocalBin }
            $NewPath = $NewPathItems -join ";"
            [Environment]::SetEnvironmentVariable("Path", $NewPath, "User")
            $env:Path = $NewPath
            Write-Host "Removed $UserLocalBin from User PATH."
        }
    } else {
        Write-Host "$UserLocalBin is not empty. Keeping directory and PATH."
        Write-Host "Remaining files: $($RemainingFiles.Name -join ', ')"
    }
}

Write-Host ''
Write-Host '=== Uninstall Complete ==='
Write-Host 'You can now install the official Claude Code using:'
Write-Host '  npm install -g @anthropic-ai/claude-code'
