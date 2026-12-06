#Requires -Version 5.1
<#
.SYNOPSIS
    把 pixelfx（像素风游戏特效集合，244 个特效）一键发布到你的 GitHub Pages。

.DESCRIPTION
    自动完成：校验 Token -> 创建仓库（不存在则建）-> 推送 main -> 开启 GitHub Pages -> 输出访问链接。
    依赖：git、curl.exe（Windows 10/11 自带）。桌面端 curl 走系统网络；国内网络对 github.com 的
    git 传输偶发 RST，脚本内置重试与 HTTP/1.1 开关。

.PARAMETER Token
    GitHub Personal Access Token，需要 repo + workflow 权限（Fine-grained 勾 Repo 全部 + Workflows: Write；
    Classic 勾 repo + workflow）。也可用环境变量 GITHUB_TOKEN / GH_TOKEN。

.PARAMETER Owner
    GitHub 用户名或组织名。留空时自动取 Token 对应用户。

.PARAMETER Repo
    仓库名，默认 pixelfx。

.PARAMETER Mode
    actions：源码推 main，由 .github/workflows/gallery.yml 构建并发布（推荐，长期可维护）。
    branch ：本地已构建的 dist/gallery 直接推到 gh-pages 分支，不走 Actions（最快，不需要 Actions 开通）。

.EXAMPLE
    .\deploy.ps1 -Token ghp_xxxxxxxxxxxxxxxxxxxx

.EXAMPLE
    $env:GITHUB_TOKEN="ghp_xxx"; .\deploy.ps1 -Repo my-pixelfx -Mode branch
#>
[CmdletBinding()]
param(
    [string]$Token = $env:GITHUB_TOKEN,
    [string]$Owner = "",
    [string]$Repo = "pixelfx",
    [ValidateSet("actions", "branch")][string]$Mode = "actions",
    [switch]$Private
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root

function Say($msg, $color = "Gray") { Write-Host $msg -ForegroundColor $color }
function Ok($msg) { Write-Host "  [ok] $msg" -ForegroundColor Green }
function Die($msg) { Write-Host "  [x]  $msg" -ForegroundColor Red; exit 1 }

function Api {
    param([string]$Method, [string]$Path, $BodyJson = $null, [string]$ApiBase = "https://api.github.com")
    $curlArgs = @(
        "-sS", "-X", $Method,
        "-H", "Authorization: Bearer $Token",
        "-H", "Accept: application/vnd.github+json",
        "-H", "X-GitHub-Api-Version: 2022-11-28",
        "-H", "User-Agent: pixelfx-deploy",
        "-w", "`n%{http_code}",
        "--max-time", "45"
    )
    if ($null -ne $BodyJson) {
        $curlArgs += @("-H", "Content-Type: application/json", "--data-binary", "@-")
        $raw = $BodyJson | & curl.exe @curlArgs "$ApiBase$Path"
    } else {
        $raw = & curl.exe @curlArgs "$ApiBase$Path"
    }
    $text = ($raw -join "`n")
    $nl = $text.LastIndexOf("`n")
    if ($nl -lt 0) { return [pscustomobject]@{ Code = 0; Json = $null; Text = $text } }
    $code = 0; [void][int]::TryParse($text.Substring($nl + 1).Trim(), [ref]$code)
    $json = $null
    $body = $text.Substring(0, $nl)
    if ($body.Trim()) { try { $json = $body | ConvertFrom-Json } catch { } }
    return [pscustomobject]@{ Code = $code; Json = $json; Text = $body }
}

Say "`npixelfx -> GitHub Pages`n" "Cyan"
if (-not $Token) {
    Say "缺少 Token。二选一：" Yellow
    Say "  1) https://github.com/settings/tokens 生成 Classic Token，勾选 repo + workflow"
    Say "  2) .\deploy.ps1 -Token ghp_xxx   或   `$env:GITHUB_TOKEN='ghp_xxx'; .\deploy.ps1"
    exit 2
}

# 1. 校验 Token
Say "1/6 校验 Token"
$me = Api GET "/user"
if ($me.Code -ne 200) { Die "Token 无效或网络不通（HTTP $($me.Code)）：$($me.Text)" }
$login = $me.Json.login
if (-not $Owner) { $Owner = $login }
Ok "已登录 $login"
if ($Owner -ne $login) { Ok "目标归属 $Owner（你可能是协作者/组织成员）" }

# 2. 建仓库
Say "2/6 检查仓库 $Owner/$Repo"
$r = Api GET "/repos/$Owner/$Repo"
if ($r.Code -eq 200) {
    Ok "仓库已存在：$($r.Json.html_url)"
} else {
    $createPath = if ($Owner -eq $login) { "/user/repos" } else { "/orgs/$Owner/repos" }
    $payload = @{ name = $Repo; private = [bool]$Private; auto_init = $false; description = "244 像素风游戏特效，代码生成，可导出精灵表（部署自 patch-gg/pixelfx）" } | ConvertTo-Json -Compress
    $c = Api POST $createPath $payload
    if ($c.Code -ne 201) { Die "创建仓库失败（HTTP $($c.Code)）：$($c.Text)" }
    Ok "已创建 https://github.com/$Owner/$Repo"
}

# 3. 推送源码
Say "3/6 推送代码"
$remote = "https://x-access-token:$Token@github.com/$Owner/$Repo.git"
& git remote remove origin 2>$null
& git remote add origin $remote
$extra = @()
if (Test-Path "deploy.ps1") { $extra += "deploy.ps1" }
if (Test-Path "README-DEPLOY.md") { $extra += "README-DEPLOY.md" }
if (Test-Path "static-server.mjs") { $extra += "static-server.mjs" }
$status = (& git status --porcelain -- @extra) -join "`n"
if ($status.Trim()) {
    & git add -- @extra
    & git -c user.name="pixelfx deploy" -c user.email="deploy@local" commit -q -m "chore: local deploy script"
    Ok "已提交本地部署脚本"
}
$pushed = $false
foreach ($attempt in 1..3) {
    & git -c http.version=HTTP/1.1 -c http.postBuffer=524288000 -c core.compression=9 push -u origin HEAD:main 2>&1 | ForEach-Object { Say "    $_" }
    if ($LASTEXITCODE -eq 0) { $pushed = $true; break }
    Say "    push 失败，第 $attempt 次重试（国内网络常见 RST，脚本自动重试）" Yellow
    Start-Sleep -Seconds (2 * $attempt)
}
if (-not $pushed) { Die "push 失败 3 次。可在本机开代理后重跑：`$env:HTTPS_PROXY='http://127.0.0.1:7890'; .\deploy.ps1" }
Ok "main 已推送"

$pagesUrl = "https://$($Owner.ToLower()).github.io/$Repo/"
$apiPages = "/repos/$Owner/$Repo/pages"

if ($Mode -eq "branch") {
    # 4b. 直接用已构建产物发布 gh-pages
    Say "4/6 [$Mode] 发布 dist/gallery -> gh-pages"
    if (-not (Test-Path "dist/gallery/index.html")) {
        Say "    未找到构建产物，先构建" Yellow
        & npm ci --registry=https://registry.npmmirror.com --no-audit --no-fund | Out-Null
        & node tools/build-gallery.mjs
    }
    $tmp = Join-Path $env:TEMP ("pixelfx-pages-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    Copy-Item -Path "dist/gallery/*" -Destination $tmp -Recurse -Force
    Push-Location $tmp
    & git init -q
    & git checkout -q -b gh-pages
    & git add -A
    & git -c user.name="pixelfx deploy" -c user.email="deploy@local" commit -q -m "pages: pixelfx gallery build"
    & git remote add origin $remote
    $ok = $false
    foreach ($attempt in 1..3) {
        & git -c http.version=HTTP/1.1 push -f origin gh-pages 2>&1 | ForEach-Object { Say "    $_" }
        if ($LASTEXITCODE -eq 0) { $ok = $true; break }
        Start-Sleep -Seconds (2 * $attempt)
    }
    Pop-Location
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    if (-not $ok) { Die "gh-pages 推送失败，检查网络" }
    Ok "gh-pages 已推送"

    Say "5/6 设置 Pages 源为 gh-pages 分支"
    $p = Api GET $apiPages
    $body = @{ source = @{ branch = "gh-pages"; path = "/" } } | ConvertTo-Json -Depth 4 -Compress
    if ($p.Code -eq 404) {
        $res = Api POST $apiPages $body
    } else {
        $res = Api PUT $apiPages $body
    }
    if ($res.Code -notin 200, 201, 204) { Say "    Pages 设置返回 HTTP $($res.Code)：$($res.Text)" Yellow } else { Ok "Pages 已开启" }
} else {
    Say "4/6 [$Mode] 开启 Pages（构建源：GitHub Actions）"
    $p = Api GET $apiPages
    if ($p.Code -eq 404) {
        $res = Api POST $apiPages (@{ build_type = "workflow" } | ConvertTo-Json -Compress)
    } else {
        $res = Api PUT $apiPages (@{ build_type = "workflow" } | ConvertTo-Json -Compress)
    }
    if ($res.Code -notin 200, 201, 204) { Say "    Pages 设置返回 HTTP $($res.Code)：$($res.Text)" Yellow } else { Ok "Pages 已开启" }

    Say "5/6 触发构建"
    $dispatch = Api POST "/repos/$Owner/$Repo/actions/workflows/gallery.yml/dispatches" (@{ ref = "main" } | ConvertTo-Json -Compress)
    if ($dispatch.Code -in 204, 200) { Ok "已触发 gallery.yml" } else { Say "    触发返回 HTTP $($dispatch.Code)（push 也会自动触发，可忽略）：$($dispatch.Text)" Yellow }
    Say "    构建进度：https://github.com/$Owner/$Repo/actions"
}

Say "6/6 完成`n" "Cyan"
Say "  仓库   https://github.com/$Owner/$Repo" "White"
Say "  页面   $pagesUrl         （首次发布约 1-2 分钟）" "White"
Say "  构建   https://github.com/$Owner/$Repo/actions" "White"
Say "`n  页面打开后是全黑底的特效画廊，点任意特效卡片可单独放大播放、换配色、翻转、导出。" "DarkGray"
