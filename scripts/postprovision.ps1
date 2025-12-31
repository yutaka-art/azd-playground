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

# azd env を取り込み（スクリプト単体実行でも動くように）
$envMap = @{}
& azd env get-values | ForEach-Object {
  $line = $_
  if ([string]::IsNullOrWhiteSpace($line)) { return }
  if ($line.TrimStart().StartsWith("#")) { return }

  if ($line -match "^(.*?)=(.*)$") {
    $k = $Matches[1].Trim()
    $v = Unquote $Matches[2]
    $envMap[$k] = $v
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

# ACR login
az acr login -n $acrName | Out-Null

# Build/push (Docker Desktop 前提)
docker build -t $image ./web
docker push $image

Write-Host "== Configure WebApp container =="

# 1) WebApp の system-assigned managed identity を有効化（既に有効でもOK）
$principalId = az webapp identity assign -g $rg -n $webAppName --query principalId -o tsv
if (-not $principalId) { throw "Failed to get principalId for webapp managed identity." }

# 2) ACR に AcrPull を付与（既にあればエラーになるので握りつぶし）
$acrId = az acr show -g $rg -n $acrName --query id -o tsv
if (-not $acrId) { throw "Failed to get ACR resource id." }

try {
  az role assignment create --assignee $principalId --scope $acrId --role "AcrPull" | Out-Null
} catch {
  # 既に割り当て済み等はここに来る（必要なら Write-Host で表示）
}

# 3) ACR pull を managed identity に切り替え（--generic-configurations を使わない）
#   az webapp config set は --acr-use-identity / --acr-identity をサポート :contentReference[oaicite:3]{index=3}
az webapp config set `
  -g $rg `
  -n $webAppName `
  --acr-use-identity true `
  --acr-identity "[system]" | Out-Null

# 4) コンテナ参照を更新（新オプション）
#   --container-image-name / --container-registry-url が正式 :contentReference[oaicite:4]{index=4}
az webapp config container set `
  --name $webAppName `
  --resource-group $rg `
  --container-image-name $image `
  --container-registry-url "https://$acrLoginServer" | Out-Null

# 5) ポート設定（App Service は 80 以外なら WEBSITES_PORT が必要）
az webapp config appsettings set `
  --name $webAppName `
  --resource-group $rg `
  --settings WEBSITES_PORT=8080 | Out-Null

az webapp restart -n $webAppName -g $rg | Out-Null

if ($endpoint) {
  Write-Host "Done. Endpoint: $endpoint"
} else {
  Write-Host "Done. (WEB_ENDPOINT not set)"
}
