Param(
  [string]$Name = "",
  [ValidateSet("data-lab:latest", "shreyash42/data-lab:latest")]
  [string]$Image = "data-lab:latest",
  [string[]]$ExtraPorts = @(),
  [string[]]$ExtraVolumes = @(),
  [switch]$SkipBuild,
  [switch]$NonInteractive,
  [switch]$StartServices,
  [switch]$CheckUi
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
if ($PSVersionTable.PSVersion.Major -ge 7) {
  $PSNativeCommandUseErrorActionPreference = $false
}

Write-Host "Standalone container setup (local repo build by default)."
if (-not $Name -and -not $NonInteractive) {
  $Name = Read-Host "Container name [datalab]"
}
if (-not $Name) { $Name = "datalab" }

$collectedVolumes = @($ExtraVolumes)
if ($collectedVolumes.Count -eq 0 -and -not $NonInteractive) {
  while ($true) {
    $hostPath = Read-Host "Host path to bind (blank to finish)"
    if (-not $hostPath) { break }
    if (-not (Test-Path -LiteralPath $hostPath)) {
      throw "Host path '$hostPath' does not exist."
    }
    $hostPath = (Resolve-Path -LiteralPath $hostPath).Path
    $containerPath = Read-Host "Container path for this mount (e.g., /home/datalab/data)"
    if (-not $containerPath.StartsWith('/')) {
      throw "An absolute container path is required."
    }
    $collectedVolumes += "$hostPath`:$containerPath"
  }
}

$useExistingImage = $SkipBuild.IsPresent
if ($Image -eq "shreyash42/data-lab:latest") {
  docker pull $Image
  if ($LASTEXITCODE -ne 0) { throw "docker pull failed for '$Image'." }
  $useExistingImage = $true
}

# Share the complete port list, automatic port selection, and repo mounts.
& (Join-Path $PSScriptRoot "build-and-run.ps1") -Name $Name -Image $Image `
  -ExtraPorts $ExtraPorts -ExtraVolumes $collectedVolumes -SkipBuild:$useExistingImage `
  -StartServices:$StartServices -CheckUi:$CheckUi
