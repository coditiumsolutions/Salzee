# Publish Salzee, zip as live_salzee_<date_time>, copy to server C:\Live, update IIS site Salzee.
# Invoked by PublishDeployLiveSalzee.bat

[CmdletBinding()]
param(
    [string]$ServerIp = "46.224.116.233",
    [string]$ServerUser = "Administrator",
    [string]$ServerPassword = $env:SALZEE_DEPLOY_PASSWORD,
    [string]$RemoteLiveRoot = "C:\Live",
    [string]$IisSiteName = "Salzee",
    [string]$IisAppPoolName = "Salzee"
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ServerPassword)) {
    throw "Server password not set. Set env SALZEE_DEPLOY_PASSWORD or pass -ServerPassword before deploying."
}

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host ("=== " + $Message) -ForegroundColor Cyan
}

$projectDir = $PSScriptRoot
$csproj = Join-Path $projectDir "Salzee.csproj"
$localRoot = Split-Path $projectDir -Parent
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$folderName = "live_salzee_$stamp"
$publishDir = Join-Path $localRoot $folderName
$zipPath = Join-Path $localRoot ($folderName + ".zip")
$remoteShareRoot = "\\$ServerIp\C$\Live"
$remotePublishDir = Join-Path $RemoteLiveRoot $folderName
$remoteZipPath = Join-Path $RemoteLiveRoot ($folderName + ".zip")

Write-Host "========================================" -ForegroundColor Green
Write-Host " Salzee Live Publish + Deploy" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host "Project : $csproj"
Write-Host "Publish : $publishDir"
Write-Host "Zip     : $zipPath"
Write-Host "Server  : $ServerIp"
Write-Host "Remote  : $remotePublishDir"
Write-Host "IIS Site: $IisSiteName"

if (-not (Test-Path $csproj)) {
    throw "Project not found: $csproj"
}

Write-Step "1/6 Publish Release (win-x64)"
if (Test-Path $publishDir) {
    Remove-Item $publishDir -Recurse -Force
}
New-Item -ItemType Directory -Path $publishDir -Force | Out-Null

dotnet publish $csproj `
    --configuration Release `
    --output $publishDir `
    --self-contained false `
    --runtime win-x64

if ($LASTEXITCODE -ne 0) {
    throw "dotnet publish failed with exit code $LASTEXITCODE"
}

if (-not (Test-Path (Join-Path $publishDir "Salzee.dll"))) {
    throw "Publish succeeded but Salzee.dll was not found in $publishDir"
}

$webConfig = Join-Path $publishDir "web.config"
if (Test-Path $webConfig) {
    $content = Get-Content $webConfig -Raw
    $updated = $content -replace 'PMS\.Web\.dll', 'Salzee.dll'
    if ($updated -ne $content) {
        Set-Content -Path $webConfig -Value $updated -NoNewline
        Write-Host "Updated web.config DLL name to Salzee.dll"
    }
}

Write-Step "2/6 Create zip"
if (Test-Path $zipPath) {
    Remove-Item $zipPath -Force
}
Compress-Archive -Path (Join-Path $publishDir "*") -DestinationPath $zipPath -CompressionLevel Optimal
Write-Host "Created $zipPath"

Write-Step "3/6 Connect to server share"
$securePassword = ConvertTo-SecureString $ServerPassword -AsPlainText -Force
$credential = New-Object System.Management.Automation.PSCredential (($ServerUser), $securePassword)

# Prefer PowerShell credential mapping; fall back to net use.
$mapped = $false
try {
    New-PSDrive -Name "LiveDeploy" -PSProvider FileSystem -Root $remoteShareRoot -Credential $credential -ErrorAction Stop | Out-Null
    $mapped = $true
    Write-Host "Mapped $remoteShareRoot as LiveDeploy:"
}
catch {
    Write-Host "PSDrive failed ($($_.Exception.Message)). Trying net use..." -ForegroundColor Yellow
    net use "\\$ServerIp\C$" /delete /y 2>$null | Out-Null
    $netArgs = @("use", "\\$ServerIp\C$", "/user:$ServerUser", $ServerPassword)
    $net = Start-Process -FilePath "net.exe" -ArgumentList $netArgs -Wait -PassThru -NoNewWindow
    if ($net.ExitCode -ne 0) {
        throw "Could not connect to \\$ServerIp\C$. Exit code $($net.ExitCode)"
    }
}

if (-not (Test-Path $remoteShareRoot)) {
    New-Item -ItemType Directory -Path $remoteShareRoot -Force | Out-Null
}

Write-Step "4/6 Copy zip and extract on server"
$remoteZipShare = Join-Path $remoteShareRoot ($folderName + ".zip")
$remoteFolderShare = Join-Path $remoteShareRoot $folderName

Copy-Item -Path $zipPath -Destination $remoteZipShare -Force
Write-Host "Copied zip to $remoteZipShare"

if (Test-Path $remoteFolderShare) {
    Remove-Item $remoteFolderShare -Recurse -Force
}
New-Item -ItemType Directory -Path $remoteFolderShare -Force | Out-Null
Expand-Archive -Path $remoteZipShare -DestinationPath $remoteFolderShare -Force
Write-Host "Extracted to $remoteFolderShare"

Write-Step "5/6 Update IIS physical path for site '$IisSiteName'"
$iisUpdated = $false
try {
    $sessionOption = New-PSSessionOption -OpenTimeout 15000 -OperationTimeout 120000
    $session = New-PSSession -ComputerName $ServerIp -Credential $credential -SessionOption $sessionOption -ErrorAction Stop
    try {
        Invoke-Command -Session $session -ScriptBlock {
            param($SiteName, $AppPoolName, $PhysicalPath)

            Import-Module WebAdministration -ErrorAction Stop

            $site = Get-Website -Name $SiteName -ErrorAction SilentlyContinue
            if (-not $site) {
                throw "IIS site '$SiteName' was not found on the server."
            }

            $poolName = $site.applicationPool
            if ([string]::IsNullOrWhiteSpace($poolName)) {
                $poolName = $AppPoolName
            }

            Write-Host "Stopping app pool '$poolName'..."
            if (Test-Path "IIS:\AppPools\$poolName") {
                if ((Get-WebAppPoolState -Name $poolName).Value -ne "Stopped") {
                    Stop-WebAppPool -Name $poolName
                    Start-Sleep -Seconds 2
                }
            }

            Write-Host "Setting physical path to $PhysicalPath"
            Set-ItemProperty -Path "IIS:\Sites\$SiteName" -Name physicalPath -Value $PhysicalPath

            # Ensure root application path matches.
            $appcmd = Join-Path $env:windir "system32\inetsrv\appcmd.exe"
            if (Test-Path $appcmd) {
                & $appcmd set app /app.name:"$SiteName/" /[path='/'].physicalPath:"$PhysicalPath" | Out-Host
            }

            Write-Host "Starting app pool '$poolName'..."
            if (Test-Path "IIS:\AppPools\$poolName") {
                Start-WebAppPool -Name $poolName
            }

            Start-Website -Name $SiteName -ErrorAction SilentlyContinue
            $verify = (Get-ItemProperty -Path "IIS:\Sites\$SiteName" -Name physicalPath).Value
            if ($verify -ne $PhysicalPath) {
                throw "IIS path verify failed. Expected '$PhysicalPath' but got '$verify'."
            }
            Write-Host "IIS site '$SiteName' now points to $verify"
        } -ArgumentList $IisSiteName, $IisAppPoolName, $remotePublishDir

        $iisUpdated = $true
    }
    finally {
        Remove-PSSession $session -ErrorAction SilentlyContinue
    }
}
catch {
    Write-Host "WinRM/IIS remote update failed: $($_.Exception.Message)" -ForegroundColor Yellow
    Write-Host "Writing remote helper script so you can finish IIS update on the server." -ForegroundColor Yellow

    $helper = @"
Import-Module WebAdministration
`$siteName = '$IisSiteName'
`$path = '$remotePublishDir'
`$site = Get-Website -Name `$siteName
if (-not `$site) { throw "Site `$siteName not found" }
`$pool = `$site.applicationPool
if (`$pool) { Stop-WebAppPool -Name `$pool -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2 }
Set-ItemProperty -Path "IIS:\Sites\`$siteName" -Name physicalPath -Value `$path
if (`$pool) { Start-WebAppPool -Name `$pool }
Start-Website -Name `$siteName -ErrorAction SilentlyContinue
Write-Host "Updated `$siteName -> `$path"
"@
    $helperPath = Join-Path $remoteShareRoot ("set_iis_" + $folderName + ".ps1")
    Set-Content -Path $helperPath -Value $helper -Encoding UTF8
    Write-Host "Helper created: $helperPath"
    Write-Host "On the server run (elevated PowerShell):"
    Write-Host "  powershell -ExecutionPolicy Bypass -File `"$remotePublishDir\..\set_iis_$folderName.ps1`"" -ForegroundColor Yellow
}

Write-Step "6/6 Cleanup local mapping"
if ($mapped) {
    Remove-PSDrive -Name "LiveDeploy" -Force -ErrorAction SilentlyContinue
}
else {
    net use "\\$ServerIp\C$" /delete /y 2>$null | Out-Null
}

Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host " DONE" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host "Local folder : $publishDir"
Write-Host "Local zip    : $zipPath"
Write-Host "Server folder: $remotePublishDir"
Write-Host "Server zip   : $remoteZipPath"
if ($iisUpdated) {
    Write-Host "IIS site '$IisSiteName' physical path updated successfully." -ForegroundColor Green
}
else {
    Write-Host "Files are on the server. Complete IIS path update if the remote helper note appeared above." -ForegroundColor Yellow
}
Write-Host ""
