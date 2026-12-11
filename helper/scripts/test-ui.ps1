Param(
  [string]$Name = "datalab",
  [ValidateRange(1, 300)][int]$TimeoutSeconds = 5,
  [switch]$FailOnUnhealthy
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
if ($PSVersionTable.PSVersion.Major -ge 7) {
  $PSNativeCommandUseErrorActionPreference = $false
}
$raw = docker container inspect $Name
if ($LASTEXITCODE -ne 0) { throw "Cannot inspect container '$Name'." }
$container = @($raw | ConvertFrom-Json)[0]
if (-not $container.State.Running) { throw "Container '$Name' is not running." }

# Test host access through Docker's actual bindings, including shifted ports.
# Spark's application UI only exists while a Spark application is running.
$endpoints = @(
  @{ Service = 'Airflow'; Port = 8080; Path = '/' },
  @{ Service = 'Spark application'; Port = 4040; Path = '/'; Optional = $true },
  @{ Service = 'Spark master'; Port = 9090; Path = '/' },
  @{ Service = 'Spark history'; Port = 18080; Path = '/' },
  @{ Service = 'Hadoop NameNode'; Port = 9870; Path = '/' },
  @{ Service = 'YARN'; Port = 8088; Path = '/' },
  @{ Service = 'Kafka UI'; Port = 9002; Path = '/' },
  @{ Service = 'pgAdmin'; Port = 8181; Path = '/' },
  @{ Service = 'Mongo Express'; Port = 8083; Path = '/' },
  @{ Service = 'Redis Commander'; Port = 8084; Path = '/' },
  @{ Service = 'Schema Registry'; Port = 8085; Path = '/apis/registry/v3/system/info' },
  @{ Service = 'Kafka Connect API'; Port = 8086; Path = '/' },
  @{ Service = 'JupyterLab'; Port = 8888; Path = '/lab' },
  @{ Service = 'Great Expectations'; Port = 8891; Path = '/' },
  @{ Service = 'Marquez API'; Port = 5000; Path = '/api/v1/namespaces' },
  @{ Service = 'Marquez UI'; Port = 3000; Path = '/' },
  @{ Service = 'Prometheus'; Port = 9095; Path = '/-/ready' },
  @{ Service = 'Grafana'; Port = 3001; Path = '/api/health' },
  @{ Service = 'Health exporter'; Port = 9105; Path = '/metrics' },
  @{ Service = 'Superset'; Port = 8090; Path = '/health' },
  @{ Service = 'Trino'; Port = 8091; Path = '/v1/info' },
  @{ Service = 'MinIO API'; Port = 9004; Path = '/minio/health/live' },
  @{ Service = 'MinIO Console'; Port = 9005; Path = '/' }
)

$results = foreach ($endpoint in $endpoints) {
  $binding = $container.NetworkSettings.Ports.PSObject.Properties["$($endpoint.Port)/tcp"]
  $url = ''
  $status = 'NOT PUBLISHED'
  $httpStatus = $null
  if ($null -ne $binding -and @($binding.Value).Count -gt 0 -and $null -ne $binding.Value) {
    $hostPort = @($binding.Value)[0].HostPort
    $url = "http://localhost:$hostPort$($endpoint.Path)"
    $response = $null
    try {
      $request = [System.Net.HttpWebRequest]::Create($url)
      $request.Timeout = $TimeoutSeconds * 1000
      $request.ReadWriteTimeout = $TimeoutSeconds * 1000
      $request.AllowAutoRedirect = $false
      $request.Proxy = $null
      $response = $request.GetResponse()
      $httpStatus = [int]$response.StatusCode
    } catch [System.Net.WebException] {
      $response = $_.Exception.Response
      if ($null -ne $response) { $httpStatus = [int]$response.StatusCode }
    } finally {
      if ($null -ne $response) { $response.Close() }
    }
    if ($null -eq $httpStatus) { $status = 'UNREACHABLE' }
    elseif ($httpStatus -ge 200 -and $httpStatus -lt 400) { $status = 'OK' }
    elseif ($httpStatus -in @(401, 403)) { $status = 'AUTH REQUIRED' }
    else { $status = 'HTTP ERROR' }
    if ($endpoint.ContainsKey('Optional') -and $endpoint.Optional -and $status -eq 'UNREACHABLE') { $status = 'IDLE (on demand)' }
  }
  [pscustomobject]@{ Service = $endpoint.Service; Status = $status; HTTP = $httpStatus; URL = $url }
}
$results | Format-Table -AutoSize
$unhealthy = @($results | Where-Object { $_.Status -in @('NOT PUBLISHED', 'UNREACHABLE', 'HTTP ERROR') })
Write-Host "$($results.Count - $unhealthy.Count)/$($results.Count) endpoints responding or idle on demand."
if ($unhealthy.Count -gt 0) {
  Write-Warning "Some services are not ready. Start them with: docker exec $Name bash /home/datalab/app/start --start-full-platform"
  if ($FailOnUnhealthy) { throw "$($unhealthy.Count) endpoints failed their HTTP checks." }
}
