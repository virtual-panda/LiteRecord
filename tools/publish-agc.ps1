#Requires -Version 7.0
<#
.SYNOPSIS
    轻录屏 · 上传已签名的 .app 到 AGC，等解析通过（可选提审）

.DESCRIPTION
    流程：取 token → 取 OBS 上传地址 → PUT 上传 → 绑定版本 → 轮询解析 → （可选）提审。

    默认**只做到解析成功就停**，不加 -Submit 不会提交审核。
    这是刻意的：提审一旦发生就进审核队列，不该由「顺手跑一下」触发。

    ⚠️ 接口状态（2026-11-09）：
      - 取 token / app-info / upload-url/for-obs 已实测 200
      - 绑定版本、编译状态、提审（v3 系列）**尚未真跑验证**，
        字段按官方文档写，首次执行请用 -DryRun 先看请求体

.PARAMETER AppFile
    已签名的 .app。省略时取 dist/ 下最新的 *-signed.app。

.PARAMETER Channel
    rel / beta / exp，决定 releaseType：rel=1（正式），beta/exp=6（测试）。

.PARAMETER Submit
    解析通过后提交审核。不加则停在「解析成功」。

.PARAMETER DryRun
    只取上传地址并打印将要发送的请求，不上传、不写 AGC。

.PARAMETER ConfigPath
    配置文件路径，默认 tools/release-config.json。

.EXAMPLE
    pwsh -NoProfile -File tools/publish-agc.ps1 -Channel beta -DryRun

.EXAMPLE
    pwsh -NoProfile -File tools/publish-agc.ps1 -Channel beta
#>
[CmdletBinding()]
param(
    [string]$AppFile,
    [ValidateSet('rel', 'beta', 'exp')]
    [string]$Channel = 'beta',
    [switch]$Submit,
    [switch]$DryRun,
    [string]$ConfigPath
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'agc-auth.ps1')

function Resolve-ReleaseConfig {
    param([string]$Path)

    $candidates = @()
    if ($Path) { $candidates += $Path }
    if ($env:LRC_RELEASE_CONFIG) { $candidates += $env:LRC_RELEASE_CONFIG }
    $candidates += (Join-Path $PSScriptRoot 'release-config.json')

    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return (Resolve-Path -LiteralPath $c).Path }
    }
    throw "找不到 release-config.json"
}

# ---------------------------------------------------------------- 配置
$configFile = Resolve-ReleaseConfig -Path $ConfigPath
$config = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json

# 把凭证路径发布到环境变量：Invoke-AgcApi 内部要重新解析一次凭证来取 client_id，
# 只给 Get-AgcToken 传参不够，它查不到就会抛「找不到凭证」。
if ($config.apiClientFile) {
    if (-not (Test-Path -LiteralPath $config.apiClientFile)) {
        throw "配置里的 apiClientFile 不存在：$($config.apiClientFile)"
    }
    $env:AGC_API_CLIENT_FILE = $config.apiClientFile
}

$appId = if ($config.appId) { $config.appId } else { Get-AgcAppId }

$releaseType = if ($Channel -eq 'rel') { 1 } else { 6 }
$releaseLabel = if ($Channel -eq 'rel') { '正式发布（releaseType=1）' } else { '测试发布（releaseType=6）' }

# ---------------------------------------------------------------- 输入
$repoRoot = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $repoRoot 'dist'

if (-not $AppFile) {
    $latest = Get-ChildItem -LiteralPath $distDir -Filter '*-signed.app' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $latest) {
        throw "dist/ 下没有 *-signed.app，请先跑 tools/sign-app.ps1 签名。"
    }
    $AppFile = $latest.FullName
}
elseif (-not [IO.Path]::IsPathRooted($AppFile)) {
    $AppFile = Join-Path $repoRoot $AppFile
}

if (-not (Test-Path -LiteralPath $AppFile)) { throw "包不存在：$AppFile" }

$fileName = Split-Path -Leaf $AppFile
$fileSize = (Get-Item -LiteralPath $AppFile).Length
$sha256 = (Get-FileHash -LiteralPath $AppFile -Algorithm SHA256).Hash.ToLower()

Write-Host ''
Write-Host '  轻录屏 · 上传 AGC' -ForegroundColor Cyan
Write-Host '  ------------------------------------' -ForegroundColor DarkGray
Write-Host ("  包      {0}  ({1:N1} KB)" -f $fileName, ($fileSize / 1KB))
Write-Host ("  sha256  {0}" -f $sha256)
Write-Host ("  appId   {0}" -f $appId)
Write-Host ("  通道    {0}" -f $releaseLabel)
Write-Host ''

if ($Channel -eq 'exp') {
    Write-Warning 'exp 通道按约定不发 AGC（只做本地/内部分发）。确认要上传请继续。'
}

# ---------------------------------------------------------------- 1. token
if ($config.apiClientFile) {
    $token = Get-AgcToken -CredentialPath $config.apiClientFile
}
else {
    $token = Get-AgcToken
}
Write-Verbose '2. token 就绪'

# ---------------------------------------------------------------- 2. 取上传地址
$query = @(
    "appId=$appId"
    "fileName=$([uri]::EscapeDataString($fileName))"
    "sha256=$sha256"
    "contentLength=$fileSize"
    "releaseType=$releaseType"
) -join '&'

$uploadResp = Invoke-AgcApi -Path "/api/publish/v2/upload-url/for-obs?$query" -Token $token
$urlInfo = $uploadResp.urlInfo
if (-not $urlInfo -or -not $urlInfo.url) {
    throw "没拿到上传地址：$($uploadResp | ConvertTo-Json -Depth 6 -Compress)"
}

Write-Host ("  上传地址已获取  objectId={0}" -f $urlInfo.objectId)

if ($DryRun) {
    Write-Host ''
    Write-Host '  [DryRun] 以下请求不会再执行：' -ForegroundColor Yellow
    Write-Host ("    PUT {0}" -f $urlInfo.url)
    Write-Host ("    绑定  PUT /api/publish/v3/app-package-info?appId={0}" -f $appId)
    Write-Host ("          body: {1}" -f '', (@{ fileName = $fileName; objectId = $urlInfo.objectId } | ConvertTo-Json -Compress))
    Write-Host ("    轮询  GET /api/publish/v3/package/compile/status?appId={0}&packageId=<返回的 packageId>" -f $appId)
    if ($Submit) {
        Write-Host ("    提审  POST /api/publish/v3/app-submit?appId={0}&releaseType={1}" -f $appId, $releaseType)
    }
    Write-Host ''
    return
}

# ---------------------------------------------------------------- 3. 上传到 OBS
# urlInfo.headers 里含 AWS4 签名，必须原样带回。
#
# ⚠️ 这里不能用 Invoke-WebRequest：它会把 Authorization 强类型解析成
#    AuthenticationHeaderValue，而 "AWS4-HMAC-SHA256 Credential=…, SignedHeaders=…,
#    Signature=…" 这种带逗号分段的值会被 .NET 判为
#    "The format of value '…' is invalid"，请求根本发不出去（2026-11-10 实测）。
#    HttpClient 的 TryAddWithoutValidation 跳过解析，原样写入。
#
# Host 交给 HttpClient 按 URL 自动填，与签名时的值一致；手动设会被拒。
# Content-Type / Content-Length 走 Content 属性，不能放进 Headers。
$obsHeaders = [ordered]@{}
foreach ($prop in $urlInfo.headers.PSObject.Properties) {
    $n = $prop.Name
    if ($n -ieq 'Host' -or $n -ieq 'Content-Type' -or $n -ieq 'Content-Length') { continue }
    $obsHeaders[$n] = [string]$prop.Value
}

Write-Host '  上传中 …' -ForegroundColor DarkGray

$fs = $null
$content = $null
$req = $null
$client = [System.Net.Http.HttpClient]::new()
$client.Timeout = [TimeSpan]::FromMinutes(10)

try {
    $req = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Put, $urlInfo.url)

    $fs = [System.IO.File]::OpenRead($AppFile)
    $content = [System.Net.Http.StreamContent]::new($fs)
    $content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::new('application/octet-stream')
    $content.Headers.ContentLength = $fileSize
    $req.Content = $content

    foreach ($name in $obsHeaders.Keys) {
        if (-not $req.Headers.TryAddWithoutValidation($name, $obsHeaders[$name])) {
            throw "OBS 拒绝了这个请求头：$name"
        }
    }

    $sendTask = $client.SendAsync($req)
    $sendTask.Wait()
    $putResp = $sendTask.Result

    if (-not $putResp.IsSuccessStatusCode) {
        $body = $putResp.Content.ReadAsStringAsync().Result
        throw ("OBS 返回 HTTP {0}：{1}" -f [int]$putResp.StatusCode, $body)
    }

    Write-Host ("  上传完成  HTTP {0}" -f [int]$putResp.StatusCode) -ForegroundColor Green
}
finally {
    if ($content) { $content.Dispose() }
    elseif ($fs) { $fs.Dispose() }
    if ($req) { $req.Dispose() }
    $client.Dispose()
}

# ---------------------------------------------------------------- 4. 绑定版本
Write-Host '  绑定版本 …' -ForegroundColor DarkGray
$bindResp = Invoke-AgcApi -Path "/api/publish/v3/app-package-info?appId=$appId" `
    -Method Put `
    -Body @{ fileName = $fileName; objectId = $urlInfo.objectId } `
    -Token $token

$packageId = $bindResp.packageId
if (-not $packageId) {
    $packageId = $bindResp.pkgId
}
if (-not $packageId) {
    Write-Warning "响应里没有 packageId，后续轮询可能失败。原始响应：$($bindResp | ConvertTo-Json -Depth 6 -Compress)"
}

Write-Host ("  已绑定  packageId={0}" -f $packageId) -ForegroundColor Green

# ---------------------------------------------------------------- 5. 轮询解析
if ($packageId) {
    Write-Host '  等待 AGC 解析 …' -ForegroundColor DarkGray

    $deadline = (Get-Date).AddMinutes(10)
    $interval = 10
    $ok = $false

    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds $interval

        # 响应形如：
        #   { "ret": {...}, "pkgStateList": [ { "pkgId": "...", "successStatus": 0 } ] }
        # successStatus: 0=正常 / 1=解析中 / 2=失败
        # ⚠️ Query 参数名是 pkgIds（复数），不是 packageId（2026-11-10 实测，写错直接 400）
        $statusResp = Invoke-AgcApi `
            -Path "/api/publish/v3/package/compile/status?appId=$appId&pkgIds=$packageId" `
            -Token $token

        $state = $null
        $list = @($statusResp.pkgStateList)
        if ($list.Count -gt 0 -and $list[0]) {
            $state = $list[0].successStatus
        }

        switch ([string]$state) {
            '0' {
                Write-Host '  解析成功' -ForegroundColor Green
                $ok = $true
            }
            '1' {
                Write-Host '    解析中 …' -ForegroundColor DarkGray
                continue
            }
            '2' {
                throw "AGC 解析失败：$($statusResp | ConvertTo-Json -Depth 6 -Compress)"
            }
            default {
                Write-Host ("    状态 {0}" -f $state) -ForegroundColor DarkGray
            }
        }
        if ($ok) { break }
    }

    if (-not $ok) { throw '等待解析超时（10 分钟）' }
}

# ---------------------------------------------------------------- 6. 提审
if ($Submit) {
    Write-Host '  提交审核 …' -ForegroundColor DarkGray
    $submitResp = Invoke-AgcApi `
        -Path "/api/publish/v3/app-submit?appId=$appId&releaseType=$releaseType" `
        -Method Post `
        -Body @{} `
        -Token $token
    Write-Host '  已提交审核' -ForegroundColor Green
    Write-Host ("  响应：{0}" -f ($submitResp | ConvertTo-Json -Depth 6 -Compress))
}
else {
    Write-Host ''
    Write-Host '  已停在「解析成功」，未提交审核。加 -Submit 才会进审核队列。' -ForegroundColor Yellow
}

Write-Host ''
