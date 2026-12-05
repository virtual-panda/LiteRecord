#Requires -Version 7.0
<#
.SYNOPSIS
    轻录屏 · AGC 发布 API 鉴权模块（供其他脚本 dot-source 使用）

.NOTES
    运行时基线为 PowerShell 7（pwsh）。文件本身用 UTF-8 无 BOM 保存即可，
    pwsh 默认按 UTF-8 读取，中文注释不会乱码。
    调用入口一律 `pwsh -NoProfile -File ...`，不要用 powershell.exe（5.1）跑。

.DESCRIPTION
    统一封装 AGC Connect API 的鉴权流程。以下四条是 2026-11-09 实测确认的结论，
    和网上不少资料（以及华为部分旧文档）不一致，改动前请先看这里：

    1. 必须用「API 客户端凭证」，不能用「服务账号（Service Account）」。
       服务账号的 JWT 换来的 token 调 /api/publish/* 一律返回
       401 `205524993 client token auth failed`，补任何请求头都无效。
       发布 API 只认 Connect API 客户端（凭证 JSON 里 type = team_client_id）。

    2. token 端点不是 oauth-login，而是 connect-api 下的：
           POST https://connect-api.cloud.huawei.com/api/oauth2/v1/token
       且 **body 必须是 JSON**：
           {"grant_type":"client_credentials","client_id":"...","client_secret":"..."}
       - 同一端点改成 form-urlencoded → 502（响应体为空，极难排查）
       - oauth-login.cloud.huawei.com/oauth2/v3/token + form → 400 parameter invalid

    3. 调业务接口要**同时**带两个请求头：
           Authorization: Bearer <token>
           client_id: <client_id>
       少 client_id 一样是 205524993。

    4. token 有效期 48 小时（JWT 里 exp - iat = 172800），缓存复用，别反复换取。

.PARAMETER CredentialPath
    agc-api-client.json 的路径。省略时按以下顺序查找：
      1. 环境变量 AGC_API_CLIENT_FILE
      2. <仓库根>/secrets/agc-api-client.json

.EXAMPLE
    . .\tools\agc-auth.ps1
    $token = Get-AgcToken
    Invoke-AgcApi -Path "/api/publish/v2/app-info?appId=$appId" -Token $token
#>

$ErrorActionPreference = 'Stop'

$script:AgcApiBase = 'https://connect-api.cloud.huawei.com'
$script:AgcTokenPath = '/api/oauth2/v1/token'

function Resolve-AgcCredentialPath {
    <#
    .SYNOPSIS
        定位 API 客户端凭证文件，找不到就抛出带指引的错误。
    #>
    [CmdletBinding()]
    param([string]$Path)

    $candidates = @()
    if ($Path) { $candidates += $Path }
    if ($env:AGC_API_CLIENT_FILE) { $candidates += $env:AGC_API_CLIENT_FILE }
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $candidates += (Join-Path $repoRoot 'secrets/agc-api-client.json')

    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            return (Resolve-Path -LiteralPath $c).Path
        }
    }

    throw @"
找不到 AGC API 客户端凭证文件。请按顺序检查：
  1. 传入 -CredentialPath 参数
  2. 设置环境变量 AGC_API_CLIENT_FILE 指向该 JSON
  3. 放到 <仓库根>/secrets/agc-api-client.json

凭证获取方式：AGC 开发者中心 → 凭证 → 开发者级凭证 → API客户端凭证 → 创建 → 下载。
注意下载的是 agc-apiclient-*.json（含 client_id / client_secret），不是服务账号的 *private.json。
"@
}

function ConvertFrom-JwtPayload {
    <#
    .SYNOPSIS
        取出 JWT 的 payload 段（不验签），用于读 exp 计算缓存过期时间。
    #>
    param([Parameter(Mandatory)][string]$Jwt)

    $parts = $Jwt.Split('.')
    if ($parts.Length -lt 2) { return $null }

    $b64 = $parts[1].Replace('-', '+').Replace('_', '/')
    switch ($b64.Length % 4) {
        2 { $b64 += '==' }
        3 { $b64 += '=' }
    }
    try {
        $json = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
        return $json | ConvertFrom-Json
    }
    catch {
        return $null
    }
}

function Get-AgcToken {
    <#
    .SYNOPSIS
        获取 AGC access token，默认优先用有效期内的缓存。

    .PARAMETER CredentialPath
        API 客户端凭证文件路径，省略则自动查找。

    .PARAMETER Force
        忽略缓存，强制重新换取。

    .PARAMETER CachePath
        缓存文件路径，默认放在系统临时目录。
    #>
    [CmdletBinding()]
    param(
        [string]$CredentialPath,
        [switch]$Force,
        [string]$CachePath
    )

    $credFile = Resolve-AgcCredentialPath -Path $CredentialPath
    $cred = Get-Content -LiteralPath $credFile -Raw -Encoding UTF8 | ConvertFrom-Json

    if (-not $cred.client_id -or -not $cred.client_secret) {
        throw "凭证文件缺少 client_id / client_secret：$credFile"
    }
    if ($cred.type -and $cred.type -ne 'team_client_id') {
        Write-Warning ("凭证 type = {0}，发布 API 需要 team_client_id（开发者级/团队级）。" -f $cred.type)
    }

    if (-not $CachePath) {
        $CachePath = Join-Path ([IO.Path]::GetTempPath()) 'lrc-agc-token.json'
    }

    $nowEpoch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

    if (-not $Force -and (Test-Path -LiteralPath $CachePath)) {
        try {
            $cache = Get-Content -LiteralPath $CachePath -Raw -Encoding UTF8 | ConvertFrom-Json
            # 同一个 client_id 且还有 5 分钟以上余量才复用
            if ($cache.client_id -eq $cred.client_id -and [long]$cache.expires_at - 300 -gt $nowEpoch) {
                Write-Verbose ("复用缓存 token，剩余 {0} 秒" -f ([long]$cache.expires_at - $nowEpoch))
                return [string]$cache.access_token
            }
        }
        catch {
            Write-Verbose "token 缓存不可用，重新换取"
        }
    }

    $payload = @{
        grant_type    = 'client_credentials'
        client_id     = $cred.client_id
        client_secret = $cred.client_secret
    } | ConvertTo-Json -Compress

    # 必须显式传 UTF8 字节，避免 5.1 按表单编码二次处理
    $bodyBytes = [Text.Encoding]::UTF8.GetBytes($payload)
    $tokenUrl = $script:AgcApiBase + $script:AgcTokenPath

    Write-Verbose "换取 token: $tokenUrl"
    try {
        $resp = Invoke-RestMethod -Uri $tokenUrl -Method Post `
            -ContentType 'application/json' -Body $bodyBytes -TimeoutSec 40
    }
    catch {
        $detail = $_.Exception.Message
        if ($_.Exception.Response) {
            try {
                $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())
                $detail += ' | ' + $sr.ReadToEnd()
            }
            catch { }
        }
        throw "获取 AGC token 失败：$detail"
    }

    $token = [string]$resp.access_token
    if (-not $token) {
        throw "AGC token 响应里没有 access_token：$($resp | ConvertTo-Json -Compress)"
    }

    # 过期时间优先取 JWT 的 exp（实测 48h），取不到再退回 expires_in
    $expiresAt = 0L
    $jwtPayload = ConvertFrom-JwtPayload -Jwt $token
    if ($jwtPayload -and $jwtPayload.exp) {
        $expiresAt = [long]$jwtPayload.exp
    }
    elseif ($resp.expires_in) {
        $expiresAt = $nowEpoch + [long]$resp.expires_in
    }
    else {
        $expiresAt = $nowEpoch + 3600
    }

    try {
        $cacheObj = @{
            client_id    = $cred.client_id
            access_token = $token
            expires_at   = $expiresAt
            saved_at     = $nowEpoch
        } | ConvertTo-Json -Compress
        [IO.File]::WriteAllText($CachePath, $cacheObj, [Text.UTF8Encoding]::new($false))
    }
    catch {
        Write-Verbose "写 token 缓存失败（不影响使用）：$($_.Exception.Message)"
    }

    Write-Verbose ("新 token，有效期至 {0}（约 {1:N1} 小时）" -f `
        ([DateTimeOffset]::FromUnixTimeSeconds($expiresAt).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')),
        (($expiresAt - $nowEpoch) / 3600))

    return $token
}

function Invoke-AgcApi {
    <#
    .SYNOPSIS
        调用 AGC Connect API，自动带鉴权头并校验 ret.code。

    .PARAMETER Path
        以 / 开头的接口路径，例如 /api/publish/v2/app-info?appId=123

    .PARAMETER Method
        GET / POST / PUT / DELETE

    .PARAMETER Body
        PowerShell 对象，会被序列化成 JSON；留空表示无 body。

    .PARAMETER Token
        已获取的 token；省略则内部调 Get-AgcToken。

    .PARAMETER CredentialPath
        凭证路径，仅在需要内部取 token 时使用。

    .PARAMETER Raw
        为真时不校验 ret.code，直接返回原始响应对象（用于探测接口）。
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [ValidateSet('GET', 'POST', 'PUT', 'DELETE')][string]$Method = 'GET',
        $Body,
        [string]$Token,
        [string]$CredentialPath,
        [switch]$Raw
    )

    $credFile = Resolve-AgcCredentialPath -Path $CredentialPath
    $cred = Get-Content -LiteralPath $credFile -Raw -Encoding UTF8 | ConvertFrom-Json

    if (-not $Token) {
        $Token = Get-AgcToken -CredentialPath $credFile
    }

    $headers = @{
        Authorization = "Bearer $Token"
        client_id     = [string]$cred.client_id
    }

    $params = @{
        Uri         = ($script:AgcApiBase + $Path)
        Method      = $Method
        Headers     = $headers
        TimeoutSec  = 60
        ErrorAction = 'Stop'
    }

    if ($null -ne $Body) {
        $params.ContentType = 'application/json'
        $params.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 10 -Compress))
    }

    try {
        $resp = Invoke-RestMethod @params
    }
    catch {
        $code = $null
        if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
        $detail = $_.Exception.Message
        if ($_.Exception.Response) {
            try {
                $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())
                $detail = $sr.ReadToEnd()
            }
            catch { }
        }
        throw ("AGC 接口失败 [{0}] {1} {2} :: {3}" -f $code, $Method, $Path, $detail)
    }

    if (-not $Raw -and $resp.ret -and $resp.ret.code -ne 0) {
        throw ("AGC 业务错误 {0}：{1}（{2} {3}）" -f $resp.ret.code, $resp.ret.msg, $Method, $Path)
    }

    return $resp
}

function Get-AgcAppId {
    <#
    .SYNOPSIS
        返回 AGC appId。

    .DESCRIPTION
        appId 不是 bundleName，是 AGC 分配的一串数字，每个应用不同，所以不写死。
        请在 tools/release-config.json 里填 appId 字段；
        位置：AGC 控制台 → 我的应用 → 应用信息。
    #>
    throw '未配置 appId。请在 tools/release-config.json 里填 appId 字段（AGC 控制台 → 我的应用 → 应用信息）。'
}
