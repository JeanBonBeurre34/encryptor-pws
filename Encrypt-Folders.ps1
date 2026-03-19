#Requires -Version 5.1
<#
.SYNOPSIS
    Recursively encrypts a folder and all its subfolders using 7-Zip with password protection.

.DESCRIPTION
    Creates one password-protected .7z archive per folder (the target folder and every
    subfolder beneath it). Each archive is placed directly in the parent of the target
    folder (at the RootPath level). After all archives are successfully created the
    original overarching folder is deleted.

.PARAMETER TargetFolder
    The top-level folder to encrypt and delete. Required.

.PARAMETER Password
    The password used to protect every archive. Prompted securely if omitted.

.PARAMETER SevenZipPath
    Path to 7z.exe. Defaults to "C:\Program Files\7-Zip\7z.exe".

.EXAMPLE
    .\Encrypt-Folders.ps1 -TargetFolder "C:\Sensitive"

.EXAMPLE
    .\Encrypt-Folders.ps1 -TargetFolder "C:\Sensitive" -Password "S3cr3t!"

.EXAMPLE
    powershell.exe -ExecutionPolicy Bypass -File ".\Encrypt-Folders.ps1" -TargetFolder "C:\Sensitive"
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Position = 0, Mandatory)]
    [string]$TargetFolder,

    [Parameter()]
    [string]$Password,

    [Parameter()]
    [string]$SevenZipPath = "C:\Program Files\7-Zip\7z.exe"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# --- Helpers ------------------------------------------------------------------

function Write-Step { param([string]$m); Write-Host "[*] $m" -ForegroundColor Cyan }
function Write-Ok   { param([string]$m); Write-Host "[+] $m" -ForegroundColor Green }
function Write-Err  { param([string]$m); Write-Host "[!] $m" -ForegroundColor Red }

function Confirm-7Zip {
    if (-not (Test-Path -LiteralPath $SevenZipPath -PathType Leaf)) {
        Write-Err "7z.exe not found at: $SevenZipPath"
        Write-Err "Install 7-Zip or pass -SevenZipPath to the correct location."
        exit 1
    }
}

function Get-SecurePassword {
    if ($Password) { return $Password }

    $s1 = Read-Host "Enter encryption password" -AsSecureString
    $s2 = Read-Host "Confirm password"          -AsSecureString

    $p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
              [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s1))
    $p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
              [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s2))

    if ($p1 -ne $p2) { Write-Err "Passwords do not match. Aborting."; exit 1 }
    if ($p1.Length -lt 4) { Write-Err "Password must be at least 4 characters."; exit 1 }
    return $p1
}

function Invoke-7Zip {
    param(
        [string]$ArchivePath,
        [string]$SourceFolder,
        [string]$Pwd
    )

    $args7z = @(
        "a",
        "-t7z",
        "-mhe=on",
        "-mx=5",
        "-r",
        "-p$Pwd",
        "--",
        $ArchivePath,
        "$SourceFolder\*"
    )

    $result = & $SevenZipPath @args7z 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Err "7-Zip failed for: $ArchivePath"
        Write-Err ($result | Out-String)
        return $false
    }
    return $true
}

# --- Core: walk tree bottom-up, zip each folder into the root parent ----------

function Invoke-EncryptTree {
    param(
        [string]$FolderPath,
        [string]$RootParent,
        [string]$Pwd
    )

    # Recurse into subfolders first (bottom-up)
    $subFolders = Get-ChildItem -LiteralPath $FolderPath -Directory
    foreach ($sub in $subFolders) {
        Invoke-EncryptTree -FolderPath $sub.FullName -RootParent $RootParent -Pwd $Pwd
    }

    # Build a flat archive name from the relative path
    $relative    = $FolderPath.Substring($RootParent.Length).TrimStart('\', '/')
    $archiveName = $relative -replace '[\\\/]', '_'
    $archivePath = Join-Path $RootParent "${archiveName}.7z"

    $hasContent = (Get-ChildItem -LiteralPath $FolderPath).Count -gt 0

    if ($hasContent) {
        Write-Step "Zipping: $FolderPath"
        Write-Step "     to: $archivePath"
        $ok = Invoke-7Zip -ArchivePath $archivePath -SourceFolder $FolderPath -Pwd $Pwd
        if (-not $ok) {
            Write-Err "Aborting - archive creation failed. Original folder NOT deleted."
            exit 1
        }
        Write-Ok "Created: $archivePath"
    } else {
        Write-Host "    (skipped empty folder: $FolderPath)" -ForegroundColor DarkGray
    }
}

# --- Entry point --------------------------------------------------------------

Confirm-7Zip

$TargetFolder = (Resolve-Path -LiteralPath $TargetFolder).Path
$RootParent   = Split-Path $TargetFolder -Parent

$pwd = Get-SecurePassword

Write-Host ""
Write-Host "Target : $TargetFolder"                       -ForegroundColor Yellow
Write-Host "Output : $RootParent\<name>.7z files"         -ForegroundColor Yellow
Write-Host "7-Zip  : $SevenZipPath"                       -ForegroundColor Yellow
Write-Host ""

if ($PSCmdlet.ShouldProcess($TargetFolder, "Encrypt recursively then delete folder")) {

    Invoke-EncryptTree -FolderPath $TargetFolder -RootParent $RootParent -Pwd $pwd

    Write-Host ""
    Write-Step "Deleting original folder: $TargetFolder"
    Remove-Item -LiteralPath $TargetFolder -Recurse -Force
    Write-Ok "Folder deleted: $TargetFolder"

    Write-Host ""
    Write-Ok "All done. Archives are in: $RootParent"
}
   
