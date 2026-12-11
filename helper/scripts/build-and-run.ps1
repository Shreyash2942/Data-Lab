Param(
  [string]$Name = "datalab",
  [string]$Image = "data-lab:latest",
  [string]$Context = "..",
  [string]$Dockerfile = "datalabcontainer/dev/base/Dockerfile",
  [string[]]$ExtraPorts = @(),
  [string[]]$ExtraVolumes = @(),
  [switch]$SkipBuild,
  [switch]$IncludeLakehousePorts,
  [switch]$StartServices,
  [switch]$CheckUi
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
if ($PSVersionTable.PSVersion.Major -ge 7) {
  $PSNativeCommandUseErrorActionPreference = $false
}
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path

if ($Context -eq "..") {
  $Context = $repoRoot
}
if ($Dockerfile -eq "datalabcontainer/dev/base/Dockerfile") {
  $Dockerfile = (Join-Path $repoRoot "datalabcontainer/dev/base/Dockerfile")
}

$localImage = "data-lab:latest"
$publishedImage = "shreyash42/data-lab:latest"
if (@($localImage, $publishedImage) -notcontains $Image) {
  throw "Use only '$localImage' or '$publishedImage'. Image IDs, digests, and other tags are blocked."
}

function Get-HostPortFromMapping {
  Param([string]$Mapping)
  if ($Mapping -notmatch "^\d+:\d+$") {
    throw "Invalid port mapping '$Mapping'. Expected format 'host:container'."
  }
  foreach ($part in $Mapping.Split(":")) {
    if ([long]$part -lt 1 -or [long]$part -gt 65535) {
      throw "Invalid port mapping '$Mapping'. Ports must be between 1 and 65535."
    }
  }
  return [int]($Mapping.Split(":")[0])
}

function Get-ContainerPortFromMapping {
  Param([string]$Mapping)
  if ($Mapping -notmatch "^\d+:\d+$") {
    throw "Invalid port mapping '$Mapping'. Expected format 'host:container'."
  }
  return [int]($Mapping.Split(":")[1])
}

function Test-HostPortFree {
  Param([int]$Port)
  $dockerPorts = @(docker ps --format "{{.Ports}}" 2>$null)
  foreach ($line in $dockerPorts) {
    $matches = [regex]::Matches($line, ":(\d+)->")
    foreach ($m in $matches) {
      if ([int]$m.Groups[1].Value -eq $Port) {
        return $false
      }
    }
  }

  try {
    $inUse = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
    if ($inUse) {
      return $false
    }
  } catch {
    # Fall back to socket bind probe below when cmdlet is unavailable.
  }

  $listener = $null
  try {
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
    $listener.Start()
    return $true
  } catch {
    return $false
  } finally {
    if ($null -ne $listener) {
      $listener.Stop()
    }
  }
}

function Get-FreeHostPort {
  Param([int]$PreferredPort, [int[]]$ReservedPorts)
  $candidate = $PreferredPort
  while ($candidate -le 65535) {
    if (($ReservedPorts -notcontains $candidate) -and (Test-HostPortFree -Port $candidate)) {
      return $candidate
    }
    $candidate++
  }
  throw "Could not find a free host port for preferred base $PreferredPort."
}

$existingNames = @(docker container ls -a --format "{{.Names}}")
if ($LASTEXITCODE -ne 0) { throw "Cannot query Docker. Check Docker Desktop is running." }
if ($existingNames -contains $Name) {
  throw "Container '$Name' already exists. Use 'docker start $Name' to reuse it, or stop and rename it before creating a replacement. No container was removed."
}

# Build the image unless explicitly skipped.
if (-not $SkipBuild) {
  Write-Host "Building image '$Image' from '$Dockerfile'..."
  docker build -t $Image -f $Dockerfile $Context
  if ($LASTEXITCODE -ne 0) {
    throw "docker build failed."
  }
} else {
  docker image inspect $Image 1>$null
  if ($LASTEXITCODE -ne 0) { throw "Local image '$Image' is missing. Run without -SkipBuild first." }
}

$defaultPorts = @(
  "8080:8080", "4040:4040", "9090:9090", "18080:18080",
  "9092:9092", "9870:9870", "8088:8088", "9083:9083", "10000:10000",
  "10001:10001", "9002:9002", "8181:8181", "8083:8083", "8084:8084", "8085:8085", "8086:8086",
  "8888:8888", "8891:8891", "5000:5000", "3000:3000", "9095:9095", "3001:3001", "9105:9105",
  "5432:5432", "27017:27017", "6379:6379",
  "8090:8090", "8091:8091", "9004:9004", "9005:9005"
)
# Lakehouse ports are part of the default published set. Keep the switch for
# backward compatibility with older invocations that passed it explicitly.

$resolvedDefaultPorts = @()
$reservedPorts = @()
foreach ($mapping in $defaultPorts) {
  $preferredHostPort = Get-HostPortFromMapping -Mapping $mapping
  $containerPort = Get-ContainerPortFromMapping -Mapping $mapping
  $resolvedHostPort = Get-FreeHostPort -PreferredPort $preferredHostPort -ReservedPorts $reservedPorts
  $reservedPorts += $resolvedHostPort
  $resolvedDefaultPorts += "$resolvedHostPort`:$containerPort"
}

$normalizedExtraPorts = @()
foreach ($mapping in $ExtraPorts) {
  $hostPort = Get-HostPortFromMapping -Mapping $mapping
  if ($reservedPorts -contains $hostPort) {
    throw "Extra host port $hostPort conflicts with mapped default ports."
  }
  if (-not (Test-HostPortFree -Port $hostPort)) {
    throw "Extra host port $hostPort is already in use. Stop conflicting process/container or choose different -ExtraPorts."
  }
  $reservedPorts += $hostPort
  $normalizedExtraPorts += $mapping
}

$datalabDir = Join-Path $repoRoot "datalabcontainer"
$stacksDir = Join-Path $repoRoot "stacks"
$defaultVolumes = @(
  "$datalabDir\app:/home/datalab/app",
  "$repoRoot\datalabconfig:/home/datalab/datalabconfig",
  "$stacksDir\python:/home/datalab/python",
  "$stacksDir\spark:/home/datalab/spark",
  "$stacksDir\airflow:/home/datalab/airflow",
  "$stacksDir\dbt:/home/datalab/dbt",
  "$stacksDir\terraform:/home/datalab/terraform",
  "$stacksDir\scala:/home/datalab/scala",
  "$stacksDir\java:/home/datalab/java",
  "$stacksDir\hive:/home/datalab/hive",
  "$stacksDir\hadoop:/home/datalab/hadoop",
  "$stacksDir\kafka:/home/datalab/kafka",
  "$stacksDir\kafka_connect:/home/datalab/kafka_connect",
  "$stacksDir\mongodb:/home/datalab/mongodb",
  "$stacksDir\minio:/home/datalab/minio",
  "$stacksDir\marquez:/home/datalab/marquez",
  "$stacksDir\postgres:/home/datalab/postgres",
  "$stacksDir\prometheus:/home/datalab/prometheus",
  "$stacksDir\redis:/home/datalab/redis",
  "$stacksDir\lakehouse:/home/datalab/lakehouse",
  "$stacksDir\schema_registry:/home/datalab/schema_registry",
  "$stacksDir\grafana:/home/datalab/grafana",
  "$stacksDir\great_expectations:/home/datalab/great_expectations",
  "$stacksDir\jupyter:/home/datalab/jupyter",
  "$stacksDir\superset:/home/datalab/superset",
  "$stacksDir\trino:/home/datalab/trino",
  "$datalabDir\runtime:/home/datalab/runtime"
)

$portArgs = @()
foreach ($p in $resolvedDefaultPorts) { $portArgs += @("-p", $p) }
foreach ($p in $normalizedExtraPorts) { $portArgs += @("-p", $p) }

$hostPortMapEntries = @()
foreach ($mapping in $resolvedDefaultPorts) {
  $parts = $mapping.Split(":")
  $hostPort = [int]$parts[0]
  $containerPort = [int]$parts[1]
  $hostPortMapEntries += "$containerPort=$hostPort"
}
$hostPortMap = $hostPortMapEntries -join ","

$volumeArgs = @()
foreach ($v in $defaultVolumes) { $volumeArgs += @("-v", $v) }
foreach ($v in $ExtraVolumes) { $volumeArgs += @("-v", $v) }

$dockerArgs = @(
  "run", "-d", "--name", $Name,
  "--user", "root",
  "--workdir", "/",
  "--label", "com.docker.compose.project=",
  "--label", "com.docker.compose.service=",
  "--label", "com.docker.compose.oneoff=",
  "-e", "CONTAINER_NAME=$Name",
  "-e", "DATALAB_UI_HOST=localhost",
  "-e", "DATALAB_HOST_PORT_MAP=$hostPortMap"
) + $portArgs + $volumeArgs + @($Image, "sleep", "infinity")

Write-Host "Starting container '$Name' from image '$Image'..."
& docker @dockerArgs
if ($LASTEXITCODE -ne 0) {
  throw "docker run failed."
}

$uiMapFile = "/home/datalab/runtime/ui-port-map.env"
$uiMapScript = @"
set -e
mkdir -p /home/datalab/runtime
cat > $uiMapFile <<'EOF'
DATALAB_UI_HOST=localhost
DATALAB_HOST_PORT_MAP=$hostPortMap
EOF
chmod 644 $uiMapFile || true
"@
$uiMapScript = $uiMapScript -replace "`r", ""
docker exec $Name sh -lc $uiMapScript 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Could not save UI port mappings in '$Name'." }

$bootstrapScript = @'
set -e
# Preserve the repo's existing Kafka data when creating a container.
bootstrap_paths=(
  /home/datalab/runtime/spark/events
  /home/datalab/runtime/spark/warehouse
  /home/datalab/runtime/spark/logs
  /home/datalab/runtime/spark/pids
  /home/datalab/runtime/kafka/data
  /home/datalab/runtime/kafka/logs
  /home/datalab/runtime/kafka/pids
  /home/datalab/runtime/kafka/zookeeper-data
  /home/datalab/runtime/java
  /home/datalab/runtime/scala
)
mkdir -p "${bootstrap_paths[@]}"
touch /home/datalab/derby.log 2>/dev/null || true
for _ in $(seq 1 20); do
  id datalab >/dev/null 2>&1 && break
  sleep 1
done
if id datalab >/dev/null 2>&1; then
  chown -R datalab:datalab /home/datalab/runtime "${bootstrap_paths[@]}" /home/datalab/derby.log 2>/dev/null || true
  chmod -R u+rwX,go+rX /home/datalab/runtime "${bootstrap_paths[@]}" /home/datalab/derby.log 2>/dev/null || true
fi

owned_paths=(
  /home/datalab/app
  /home/datalab/datalabconfig
  /home/datalab/airflow
  /home/datalab/dbt
  /home/datalab/lakehouse
  /home/datalab/hadoop
  /home/datalab/hive
  /home/datalab/java
  /home/datalab/kafka
  /home/datalab/kafka_connect
  /home/datalab/mongodb
  /home/datalab/minio
  /home/datalab/marquez
  /home/datalab/postgres
  /home/datalab/prometheus
  /home/datalab/python
  /home/datalab/redis
  /home/datalab/schema_registry
  /home/datalab/runtime
  /home/datalab/scala
  /home/datalab/spark
  /home/datalab/terraform
  /home/datalab/grafana
  /home/datalab/great_expectations
  /home/datalab/jupyter
  /home/datalab/superset
  /home/datalab/trino
  /home/datalab/derby.log
)
for p in "${owned_paths[@]}"; do
  [ -e "$p" ] || continue
  chown -R datalab:datalab "$p" 2>/dev/null || true
  chmod -R u+rwX,go+rX "$p" 2>/dev/null || true
done
'@
$bootstrapScript = $bootstrapScript -replace "`r", ""
docker exec $Name bash -lc $bootstrapScript 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Workspace setup failed in '$Name'." }

Write-Output "Container $Name started from $Image."
Write-Output "Published ports:"
foreach ($p in $resolvedDefaultPorts) {
  Write-Output "  - $p"
}
if ($normalizedExtraPorts.Count -gt 0) {
  foreach ($p in $normalizedExtraPorts) {
    Write-Output "  - $p (extra)"
  }
}
Write-Output "Enter with: docker exec -it -w / $Name bash"
if ($StartServices) {
  Write-Host "Starting the full Data Lab platform..."
  docker exec $Name bash /home/datalab/app/start --start-full-platform
  $serviceExitCode = $LASTEXITCODE
  if ($serviceExitCode -ne 0) {
    Write-Warning "Service startup returned exit code $serviceExitCode. Check the service logs."
  }
}
if ($CheckUi) {
  & (Join-Path $PSScriptRoot "test-ui.ps1") -Name $Name
}
if ($StartServices -and $serviceExitCode -ne 0) {
  throw "The container is running, but full platform startup failed."
}
