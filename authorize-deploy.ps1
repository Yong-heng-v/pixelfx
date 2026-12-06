#Requires -Version 5.1
<#
  用 GitHub Device Flow 完成授权 -> 自动建仓库 -> 推送 -> 开 Pages -> 验证上线。
  不需要用户手动生成 PAT，只需在浏览器输入一次性代码并点 Authorize。
#>
param(
    [Parameter(Mandatory = $true)][string]$DeviceCode,
    [int]$Interval = 5,
    [int]$ExpiresIn = 900,
    [string]$Repo = "pixelfx",
    [ValidateSet("actions", "branch")][string]$Mode = "branch"
)

$ErrorActionPreference = "Continue"
$Root = "C:\Users\chenghao\Documents\deepseek-harness\default-workspace\pixelfx"
$ClientId = "Iv1.b507a08c87ecfe98"

function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m) }

Log "等待 GitHub 授权（device_code 轮询，最长 $ExpiresIn 秒）..."
$token = $null
$deadline = (Get-Date).AddSeconds($ExpiresIn)
$body = "client_id=$ClientId&device_code=$DeviceCode&grant_type=urn:ietf:params:oauth:grant-type:device_code"

while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds $Interval
    $raw = & curl.exe -sS -X POST "https://github.com/login/oauth/access_token" -H "Accept: application/json" -H "Content-Type: application/x-www-form-urlencoded" -d $body --max-time 30 2>$null
    $j = $null
    try { $j = ($raw -join "") | ConvertFrom-Json } catch { }
    if ($null -eq $j) { Log "响应解析失败：$raw"; continue }
    if ($j.access_token) {
        $token = $j.access_token
        Log "授权成功，拿到 token（scope: $($j.scope)）"
        break
    }
    switch ($j.error) {
        "authorization_pending" { continue }
        "slow_down" { $Interval += 5; Log "slow_down -> 间隔 $Interval s" }
        "expired_token" { Log "代码已过期"; exit 3 }
        "access_denied" { Log "用户拒绝了授权"; exit 4 }
        default { Log "错误：$($j.error) $($j.error_description)"; exit 5 }
    }
}
if (-not $token) { Log "超时，未获得授权"; exit 6 }

Log "开始部署（模式 $Mode）"
$env:GITHUB_TOKEN = $token
Set-Location $Root
& powershell -NoProfile -ExecutionPolicy Bypass -File "$Root\deploy.ps1" -Token $token -Repo $Repo -Mode $Mode 2>&1 | ForEach-Object { Log "  $_" }
$deployExit = $LASTEXITCODE
Log "deploy.ps1 退出码 $deployExit"

# 取回 owner 用于验证
$me = & curl.exe -sS -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" -H "User-Agent: px" "https://api.github.com/user" --max-time 30 | ConvertFrom-Json
$owner = $me.login
$url = "https://$($owner.ToLower()).github.io/$Repo/"
Log "仓库：https://github.com/$owner/$Repo"
Log "页面：$url"

if ($Mode -eq "branch") {
    $pages = & curl.exe -sS -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" -H "User-Agent: px" -X POST "https://api.github.com/repos/$owner/$Repo/pages/builds" --max-time 30
    Log "触发 pages build: $pages"
}

Log "轮询页面直到上线（最多 5 分钟）"
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 10
    $code = & curl.exe -sS -o NUL -w "%{http_code}" --max-time 20 $url
    Log "  $url -> $code"
    if ($code -eq "200") { $ok = $true; break }
}
if ($ok) { Log "上线成功：$url" } else { Log "页面尚未 200，稍后会自动生效（gh-pages 首次发布有时要几分钟）" }

# 把 origin 还原成干净地址，避免 token 留在 .git/config
Set-Location $Root
& git remote set-url origin "https://github.com/$owner/$Repo.git"
Log "origin 已还原为 https://github.com/$owner/$Repo.git"
Log "DONE"
