#Requires -Version 7.0
<#
.SYNOPSIS
    轻录屏 · 用 AGC 发布证书给 .app 签名

.DESCRIPTION
    调 hap-sign-tool.jar 给 App Pack（.app）签名，签完可选自检。

    材料与路径全部来自 tools/release-config.json，不写死在脚本里：
      密钥库  keystoreFile（PKCS12 / keyAlias / EC 256）
      证书    appCertFile
      Profile profileFile（type=release，其 bundleName 必须与工程一致）
    签完加 -Verify 会跑 verify-app，判定 Verify success 即证书链完整。

.PARAMETER InApp
    待签名的 .app。省略时自动取 dist/ 下最新的 *-unsigned.app。

.PARAMETER OutApp
    输出路径。省略时与输入同目录，文件名把 -unsigned 换成 -signed。

.PARAMETER ConfigPath
    配置文件路径，默认 tools/release-config.json，可用 LRC_RELEASE_CONFIG 覆盖。

.PARAMETER Verify
    签完立即跑 verify-app 自检。

.PARAMETER PromptPassword
    交互输入密钥库口令，不读任何文件。适合正式发版这种必须要人参与的场景。

.NOTES
    口令来源优先级（高到低）：
      1. 环境变量 LRC_KEY_PWD          —— CI / 临时覆盖
      2. -PromptPassword                —— 人工输入
      3. release-config.json 的 keyPwdDpapi（DPAPI 密文）
      4. release-config.json 的 keyPwdFile（明文，仅向后兼容，会告警）

    DPAPI 密文只能在「加密它的同一台机器 + 同一 Windows 账户」下解开。
    换机器或重装系统后请改用 -PromptPassword 或手机备份里的明文口令。

.EXAMPLE
    pwsh -NoProfile -File tools/sign-app.ps1 -Verify

.EXAMPLE
    pwsh -NoProfile -File tools/sign-app.ps1 -PromptPassword -Verify

.EXAMPLE
    pwsh -NoProfile -File tools/sign-app.ps1 -InApp dist/app-lr-beta-yymmdd-hhmmss-unsigned.app
#>
[CmdletBinding()]
param(
    [string]$InApp,
    [string]$OutApp,
    [string]$ConfigPath,
    [switch]$Verify,
    [switch]$PromptPassword
)

$ErrorActionPreference = 'Stop'

function Read-KeystorePassword {
    <#
    .SYNOPSIS
        按优先级取密钥库口令，不把口令写进任何日志。
    #>
    param(
        [Parameter(Mandatory)]
        $Config,
        [switch]$Prompt
    )

    if ($env:LRC_KEY_PWD) {
        Write-Verbose '口令来源：环境变量 LRC_KEY_PWD'
        return $env:LRC_KEY_PWD
    }

    if ($Prompt) {
        $sec = Read-Host -Prompt '  密钥库口令' -AsSecureString
        $plain = [pscredential]::new('x', $sec).GetNetworkCredential().Password
        if (-not $plain) { throw '未输入口令。' }
        Write-Verbose '口令来源：交互输入'
        return $plain
    }

    if ($Config.keyPwdDpapi) {
        if (-not (Test-Path -LiteralPath $Config.keyPwdDpapi)) {
            throw "keyPwdDpapi 指向的文件不存在：$($Config.keyPwdDpapi)"
        }
        $bytes = [IO.File]::ReadAllBytes($Config.keyPwdDpapi)
        try {
            $dec = [System.Security.Cryptography.ProtectedData]::Unprotect($bytes, $null, 1)
        }
        catch {
            throw ('DPAPI 解密失败。该文件只能在加密它的同一台机器、同一 Windows 账户下解开；' +
                   '换机后请用 -PromptPassword，或用冷备份里的明文口令。')
        }
        Write-Verbose '口令来源：DPAPI 密文'
        return [Text.Encoding]::UTF8.GetString($dec).Trim()
    }

    if ($Config.keyPwdFile) {
        Write-Warning '正在使用明文口令文件，建议改用 keyPwdDpapi 或 -PromptPassword。'
        return (Get-Content -LiteralPath $Config.keyPwdFile -Raw).Trim()
    }

    throw '找不到口令来源：请配置 keyPwdDpapi、加 -PromptPassword，或设置 LRC_KEY_PWD。'
}

function ConvertTo-CleanPath {
    <#
    .SYNOPSIS
        清理环境变量里的路径值。

    .DESCRIPTION
        DevEco 会把 DEVECO_SDK_HOME 设成带双引号的字符串
        （实测值：`"C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin"`，
        连指向的目录都不对）。不清掉引号，Join-Path 会报
        「找不到驱动器。名为 "C 的驱动器不存在」。
    #>
    param([string]$Value)

    if (-not $Value) { return '' }
    return $Value.Trim().Trim('"').Trim("'").Trim()
}

function Resolve-ReleaseConfig {
    param([string]$Path)

    $candidates = @()
    if ($Path) { $candidates += $Path }
    if ($env:LRC_RELEASE_CONFIG) { $candidates += $env:LRC_RELEASE_CONFIG }
    $candidates += (Join-Path $PSScriptRoot 'release-config.json')

    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            return (Resolve-Path -LiteralPath $c).Path
        }
    }
    throw "找不到 release-config.json（可用 -ConfigPath 或环境变量 LRC_RELEASE_CONFIG 指定）"
}

function Resolve-JavaExe {
    param($Config)

    if ($Config.javaExe -and (Test-Path -LiteralPath $Config.javaExe)) {
        return (Resolve-Path -LiteralPath $Config.javaExe).Path
    }
    if ($env:JAVA_HOME) {
        $javaHome = ConvertTo-CleanPath $env:JAVA_HOME
        $name = if ($IsWindows) { 'java.exe' } else { 'java' }
        $p = Join-Path $javaHome "bin/$name"
        if (Test-Path -LiteralPath $p) { return $p }
    }
    if ($IsWindows) {
        $p = 'C:\Program Files\Huawei\DevEco Studio\jbr\bin\java.exe'
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $cmd = Get-Command java -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    throw "找不到 java。请设置 JAVA_HOME，或在 release-config.json 里填 javaExe。"
}

function Resolve-SignToolJar {
    param($Config)

    if ($Config.signToolJar -and (Test-Path -LiteralPath $Config.signToolJar)) {
        return (Resolve-Path -LiteralPath $Config.signToolJar).Path
    }

    $roots = @()
    if ($env:DEVECO_SDK_HOME) { $roots += (ConvertTo-CleanPath $env:DEVECO_SDK_HOME) }
    if ($env:COMMANDLINE_TOOL_DIR) {
        $clt = ConvertTo-CleanPath $env:COMMANDLINE_TOOL_DIR
        $roots += (Join-Path $clt 'sdk')
        $roots += $clt
    }
    if ($IsWindows) { $roots += 'C:\Program Files\Huawei\DevEco Studio\sdk\default' }

    $relatives = @(
        'openharmony/toolchains/lib/hap-sign-tool.jar',
        'toolchains/lib/hap-sign-tool.jar',
        'sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar'
    )

    foreach ($root in $roots) {
        foreach ($rel in $relatives) {
            $p = Join-Path $root $rel
            if (Test-Path -LiteralPath $p) { return (Resolve-Path -LiteralPath $p).Path }
        }
    }
    throw @"
找不到 hap-sign-tool.jar。按顺序检查：
  1. release-config.json 里的 signToolJar
  2. 环境变量 DEVECO_SDK_HOME（指向 sdk 目录）
  3. 环境变量 COMMANDLINE_TOOL_DIR（Linux 的 Command Line Tools 安装目录）
"@
}

# ---------------------------------------------------------------- 配置
$configFile = Resolve-ReleaseConfig -Path $ConfigPath
$config = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json

$repoRoot = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $repoRoot 'dist'

# ---------------------------------------------------------------- 输入
if (-not $InApp) {
    $latest = Get-ChildItem -LiteralPath $distDir -Filter '*-unsigned.app' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $latest) {
        throw "dist/ 下没有 *-unsigned.app，请先跑 tools/package-channel.ps1 打包。"
    }
    $InApp = $latest.FullName
}
elseif (-not [IO.Path]::IsPathRooted($InApp)) {
    $InApp = Join-Path $repoRoot $InApp
}

if (-not (Test-Path -LiteralPath $InApp)) { throw "输入包不存在：$InApp" }

if (-not $OutApp) {
    $dir = Split-Path -Parent $InApp
    $leaf = [IO.Path]::GetFileName($InApp)
    if ($leaf -match '-unsigned\.app$') {
        $leaf = $leaf -replace '-unsigned\.app$', '-signed.app'
    }
    else {
        $leaf = [IO.Path]::GetFileNameWithoutExtension($leaf) + '-signed.app'
    }
    $OutApp = Join-Path $dir $leaf
}
elseif (-not [IO.Path]::IsPathRooted($OutApp)) {
    $OutApp = Join-Path $repoRoot $OutApp
}

# ---------------------------------------------------------------- 材料校验
foreach ($key in 'keystoreFile', 'appCertFile', 'profileFile') {
    if (-not $config.$key) { throw "release-config.json 缺少字段：$key" }
    if (-not (Test-Path -LiteralPath $config.$key)) { throw "配置的 $key 不存在：$($config.$key)" }
}

$keystorePwd = Read-KeystorePassword -Config $config -Prompt:$PromptPassword
if (-not $keystorePwd) { throw '取到的密钥库口令为空。' }

$java = Resolve-JavaExe -Config $config
$jar = Resolve-SignToolJar -Config $config

# ---------------------------------------------------------------- 签名
Write-Host ''
Write-Host '  轻录屏 · 发布签名' -ForegroundColor Cyan
Write-Host '  ------------------------------------' -ForegroundColor DarkGray
Write-Host ("  输入    {0}" -f (Split-Path -Leaf $InApp))
Write-Host ("  输出    {0}" -f (Split-Path -Leaf $OutApp))
Write-Host ("  密钥库  {0} (alias={1})" -f (Split-Path -Leaf $config.keystoreFile), $config.keyAlias)
Write-Host ("  Profile {0}" -f (Split-Path -Leaf $config.profileFile))
Write-Host ''

if (Test-Path -LiteralPath $OutApp) { Remove-Item -LiteralPath $OutApp -Force }

$signArgs = @(
    '-jar', $jar, 'sign-app'
    '-mode', 'localSign'
    '-keyAlias', $config.keyAlias
    '-signAlg', 'SHA256withECDSA'
    '-appCertFile', $config.appCertFile
    '-profileFile', $config.profileFile
    '-keystoreFile', $config.keystoreFile
    '-inFile', $InApp
    '-outFile', $OutApp
    '-keyPwd', $keystorePwd
    '-keystorePwd', $keystorePwd
    '-signCode', '1'
)

& $java @signArgs
$signExit = $LASTEXITCODE

if ($signExit -ne 0 -or -not (Test-Path -LiteralPath $OutApp)) {
    throw "签名失败（exit=$signExit）"
}

$sizeKb = [Math]::Round((Get-Item -LiteralPath $OutApp).Length / 1KB, 1)
Write-Host ''
Write-Host ("  签名完成  {0}  ({1} KB)" -f (Split-Path -Leaf $OutApp), $sizeKb) -ForegroundColor Green

# ---------------------------------------------------------------- 自检
if ($Verify) {
    Write-Host ''
    Write-Host '  自检 verify-app …' -ForegroundColor DarkGray

    $chainOut = Join-Path ([IO.Path]::GetTempPath()) 'lrc-verify-chain.cer'
    $profileOut = Join-Path ([IO.Path]::GetTempPath()) 'lrc-verify-profile.p7b'

    # 注意：这里不要用 `'-inFile', $OutApp` 这种逗号写法，
    # PowerShell 会把它们拼成单个参数，java 侧报
    # `Param {-key value} must in pairs`。
    & $java -jar $jar verify-app -inFile $OutApp -outCertChain $chainOut -outProfile $profileOut

    if ($LASTEXITCODE -ne 0) { throw "verify-app 失败（exit=$LASTEXITCODE）" }
    Write-Host '  自检通过' -ForegroundColor Green
}

Write-Host ''
Write-Host ("  产物：{0}" -f $OutApp)
Write-Host ''
