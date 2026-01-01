Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Unquote([string]$s) {
  if ($null -eq $s) { return $s }
  $t = $s.Trim()
  if (($t.StartsWith('"') -and $t.EndsWith('"')) -or ($t.StartsWith("'") -and $t.EndsWith("'"))) {
    return $t.Substring(1, $t.Length - 2)
  }
  return $t
}

function Require-Command([string]$name) {
  if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
    throw "Required command not found: $name"
  }
}

Require-Command "azd"
Require-Command "az"
Require-Command "docker"

# azd env を取り込み（クォート除去込み）
& azd env get-values | ForEach-Object {
  $line = $_
  if ([string]::IsNullOrWhiteSpace($line)) { return }
  if ($line.TrimStart().StartsWith("#")) { return }
  if ($line -match "^(.*?)=(.*)$") {
    $k = $Matches[1].Trim()
    $v = Unquote $Matches[2]
    [System.Environment]::SetEnvironmentVariable($k, $v)
  }
}

$rg             = Unquote $env:AZURE_RESOURCE_GROUP
$acrName        = Unquote $env:ACR_NAME
$acrLoginServer = Unquote $env:ACR_LOGIN_SERVER
$webAppName     = Unquote $env:WEBAPP_NAME
$endpoint       = Unquote $env:WEB_ENDPOINT

if (-not $rg -or -not $acrName -or -not $acrLoginServer -or -not $webAppName) {
  throw "Required env vars not found. rg=$rg acrName=$acrName loginServer=$acrLoginServer webApp=$webAppName"
}

$imageRepo = "web"
$imageTag  = (Get-Date).ToString("yyyyMMddHHmmss")
$image     = "$acrLoginServer/$imageRepo`:$imageTag"

Write-Host "== Build & push: $image =="

# ACR login & push（ここはGraph不要）
az acr login -n $acrName | Out-Null
docker build -t $image ./web
docker push $image

Write-Host "== Configure WebApp container =="

# (Bicepで acrUseManagedIdentityCreds: true + AcrPull 付与済み前提)
# タグを更新（immutable tag運用なので必須）
az webapp config container set `
  --name $webAppName `
  --resource-group $rg `
  --container-image-name $image `
  --container-registry-url "https://$acrLoginServer" | Out-Null

# ポート設定
az webapp config appsettings set `
  --name $webAppName `
  --resource-group $rg `
  --settings WEBSITES_PORT=8080 | Out-Null

# 再起動で pull を促す（公式の手順でも restart で pull） :contentReference[oaicite:6]{index=6}
az webapp restart -n $webAppName -g $rg | Out-Null

Write-Host "Done. Endpoint: $endpoint"
