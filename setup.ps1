<#
  Claude Code Green Setup
  Goals:
    - User directory only keeps entry points
    - Resources/history/config all in Green .claude
    - Agent uses host environment (no HOME/USERPROFILE redirection)
  Options:
    -NoPersistPath  Only update current session PATH
#>
param(
  [switch]$NoPersistPath,
  [switch]$NoCcShortcut
)

Write-Host '=== Claude Code Green Setup ==='

$GreenRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ExePath     = Join-Path $GreenRoot "claude.exe"
$LocalBin    = Join-Path $GreenRoot ".local\bin" 
$UserLocalBin = Join-Path $env:USERPROFILE ".local\bin"
$ProjectData = Join-Path $GreenRoot ".claude"
$UserDataLink = Join-Path $env:USERPROFILE ".claude"

if (-not (Test-Path $ExePath)) {
  Write-Error 'claude.exe not found'
  exit 1
}

# Ensure directories exist
New-Item -ItemType Directory -Path $UserLocalBin -Force | Out-Null
New-Item -ItemType Directory -Path $ProjectData -Force | Out-Null

function Ensure-Junction {
  param(
    [string]$Link,
    [string]$Target
  )

  # Check if target exists
  if (-not (Test-Path $Target)) {
    New-Item -ItemType Directory -Path $Target -Force | Out-Null
  }

  if (Test-Path $Link) {
    $item = Get-Item $Link -ErrorAction SilentlyContinue
    
    # Check if it is a reparse point (symlink/junction)
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
      # It is a link, safe to remove and recreate
      try {
        Remove-Item -Path $Link -Force -Recurse -ErrorAction Stop
        Write-Host ("Removed existing junction: {0}" -f $Link)
      } catch {
        Write-Error ("Failed to remove existing junction: {0}" -f $_.Exception.Message)
        return
      }
    } else {
      # It is a real directory (User Data), we must backup it
      $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
      $backupPath = "$Link.bak.$timestamp"
      try {
        Rename-Item -Path $Link -NewName $backupPath -ErrorAction Stop
        Write-Warning ("Existing user data backed up to: {0}" -f $backupPath)
      } catch {
        Write-Error ("Failed to backup existing user data: {0}" -f $_.Exception.Message)
        return
      }
    }
  }

  # Create new junction
  try {
    cmd /c "mklink /J `"$Link`" `"$Target`"" | Out-Null
    if (Test-Path $Link) {
        Write-Host ("Junction created: {0} -> {1}" -f $Link, $Target) -ForegroundColor Green
    } else {
        Write-Error "Junction creation failed silently."
    }
  } catch {
    Write-Error ("Create junction failed: {0}" -f $_.Exception.Message)
  }
}

# Clean user directory entries
$RemoveList = @(
  (Join-Path $UserLocalBin "claude.cmd"),
  (Join-Path $UserLocalBin "claude.ps1"),
  (Join-Path $UserLocalBin "claude.exe")
)
foreach ($item in $RemoveList) {
  if (Test-Path $item) {
    Remove-Item -Path $item -Force -ErrorAction SilentlyContinue
  }
}

# Clean green directory entries
if (Test-Path (Join-Path $LocalBin "claude.cmd")) {
  Remove-Item -Path (Join-Path $LocalBin "claude.cmd") -Force -ErrorAction SilentlyContinue
}

# Map user .claude to green .claude
Ensure-Junction -Link $UserDataLink -Target $ProjectData

# Create system entry point
$UserWrapperLines = @(
  '@echo off',
  'setlocal',
  'rem System entry checks for CCR service then starts Claude Code',
  'rem Keep HOME/USERPROFILE as is, only set Git Bash path',
  'rem Try to find Git Bash',
  'set "CLAUDE_CODE_GIT_BASH_PATH="',
  'for /f "delims=" %%i in (''where git'') do set "GIT_CMD=%%i"',
  'if defined GIT_CMD (',
  '  for %%i in ("%GIT_CMD%") do set "GIT_BIN_DIR=%%~dpi"',
  '  if exist "%GIT_BIN_DIR%bash.exe" set "CLAUDE_CODE_GIT_BASH_PATH=%GIT_BIN_DIR%bash.exe"',
  ')',
  'if not defined CLAUDE_CODE_GIT_BASH_PATH (',
  '  if exist "C:\Program Files\Git\bin\bash.exe" set "CLAUDE_CODE_GIT_BASH_PATH=C:\Program Files\Git\bin\bash.exe"',
  ')',
  'rem Check CC config for proxy settings',
  'powershell -NoProfile -ExecutionPolicy Bypass -Command ^',
  '  "$ErrorActionPreference = ''Stop''; ^',
  '   $settingsPath = Join-Path ''%~dp0..\..\.claude\settings.json''; ^',
  '   if (Test-Path $settingsPath) { ^',
  '     try { ^',
  '       $json = Get-Content $settingsPath -Raw | ConvertFrom-Json; ^',
  '       $url = $json.env.ANTHROPIC_BASE_URL; ^',
  '       if ($url -match ''(localhost|127\.0\.0\.1):(\d+)'') { ^',
  '         $port = $matches[2]; ^',
  '         if (-not (Test-NetConnection -ComputerName 127.0.0.1 -Port $port -InformationLevel Quiet)) { ^',
  '           exit 1; ^',
  '         } ^',
  '       } ^',
  '     } catch { exit 0 } ^',
  '   } exit 0"',
  'if %ERRORLEVEL% NEQ 0 (',
  '  echo [WARNING] Claude Code Router (CCR) service is NOT running on the configured port.',
  '  echo Claude Code may fail to connect.',
  '  echo Run "ccr start" to enable routing.',
  '  timeout /t 3',
  ')',
  'rem Start Claude Code',
  ('"{0}" %*' -f $ExePath),
  'endlocal'
)
[System.IO.File]::WriteAllLines((Join-Path $UserLocalBin "claude.cmd"), $UserWrapperLines, [System.Text.Encoding]::Default)

Write-Host ('global entry: {0}\claude.cmd' -f $UserLocalBin)

# Check for CCR path conflicts
$SystemPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($SystemPath -like "*claude-code-router*") {
    Write-Warning "Detected existing CCR installation in PATH."
    Write-Warning "This may conflict with the Green Edition's 'ccr' command."
    Write-Warning "Please manually remove old CCR paths from your environment variables if you encounter issues."
}

# Generate ccr.cmd (Global)
$CcrCmdPath = Join-Path $UserLocalBin "ccr.cmd"
$CliJsPath = Join-Path $GreenRoot "claude-code-router\packages\cli\dist\cli.js"
$CcrHomePath = Join-Path $GreenRoot ".ccr"

$CcrWrapperLines = @(
  '@echo off',
  'setlocal',
  ('set "CCR_HOME={0}"' -f $CcrHomePath),
  'if not exist "%CCR_HOME%" mkdir "%CCR_HOME%"',
  ('node "{0}" %*' -f $CliJsPath),
  'endlocal'
)

[System.IO.File]::WriteAllLines($CcrCmdPath, $CcrWrapperLines, [System.Text.Encoding]::ASCII)
Write-Host ('ccr entry: {0}' -f $CcrCmdPath)

# Generate cc.cmd (Shortcut in Green Root)
$CcCmdPath = Join-Path $GreenRoot "cc.cmd"
$CcWrapperLines = @(
  '@echo off',
  'rem Start CCR in background (hidden) if not running',
  'powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath ''ccr'' -ArgumentList ''start'' -WindowStyle Hidden"',
  'rem Run Claude Code',
  'call claude %*'
)
[System.IO.File]::WriteAllLines($CcCmdPath, $CcWrapperLines, [System.Text.Encoding]::ASCII)
Write-Host ('cc shortcut: {0}' -f $CcCmdPath)

# Register cc.cmd to environment variables (UserLocalBin) if not disabled
if (-not $NoCcShortcut) {
  $GlobalCcCmdPath = Join-Path $UserLocalBin "cc.cmd"
  [System.IO.File]::WriteAllLines($GlobalCcCmdPath, $CcWrapperLines, [System.Text.Encoding]::ASCII)
  Write-Host ('global cc shortcut: {0}' -f $GlobalCcCmdPath)
}


# Update PATH
if (-not $NoPersistPath) {
  $UserPath = [Environment]::GetEnvironmentVariable("Path","User")
  $PathItems = @()
  if ($UserPath) { $PathItems = $UserPath -split ";" }
  $filtered = $PathItems | Where-Object { $_ -and ($_ -notin @($UserLocalBin, $LocalBin, $GreenRoot)) }
  $newPath = ($UserLocalBin + ';' + ($filtered -join ';')).TrimEnd(';')
  if ($newPath -ne $UserPath) {
    [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
    Write-Host ('set PATH: {0}' -f $UserLocalBin)
    $env:Path = $newPath
  } else {
    Write-Host ('PATH ok: {0}' -f $UserLocalBin)
  }
} else {
  $env:Path = "$UserLocalBin;$env:Path"
  Write-Host ('session PATH: {0}' -f $UserLocalBin)
}

Write-Host ''
Write-Host 'verify:'
Write-Host '  - new PowerShell: claude --version'
Write-Host '  - junction: C:\Users\%USERNAME%\.claude -> Green .claude'
Write-Host ''
Write-Host ('revert: remove {0} from PATH' -f $UserLocalBin)
