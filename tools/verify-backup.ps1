#Requires -Version 7.0
<#
.SYNOPSIS
    轻录屏 · 校验发布密钥库备份是否真的可用

.DESCRIPTION
    拿任意一份 p12（例如从手机冷备份里导出来的那份）+ 对应口令 + 证书链，
    验证四件事：

      1. 口令对不对（能不能打开这个库）
      2. 里面有没有私钥
      3. 私钥和 .cer 里的发布证书是不是同一对（公钥比对）
      4. 发布证书还剩多久到期

    ⚠️ 为什么必须一起看 .cer：
    p12 里内嵌的证书是当年生成 CSR 时 keytool 自造的**占位自签名证书**
    （Subject 是 "Another Choice Project"，有效期到 2076 年）。
    它不是发布证书，拿它算到期日会得出荒谬的结论。真正的发布证书只在
    .cer 里，只有把 p12 私钥的公钥和 .cer 里某张证书的公钥对上，
    才算证明「这套材料是配套的」。

    没验证过的备份不算备份。建议每半年、以及每次换机器前跑一次。

.PARAMETER P12Path
    待校验的 p12。默认取 release-config.json 里的 keystoreFile。

.PARAMETER CertPath
    发布证书链。默认取 release-config.json 里的 appCertFile。
    不提供时只能验证密钥库本身，无法验证配对。

.PARAMETER PwdFile
    明文口令文件。仅用于「从冷备恢复」的演练场景。

.PARAMETER PromptPassword
    交互输入口令。不读任何文件。

.PARAMETER CompareWith
    比对基准 p12。默认取 release-config.json 里的 keystoreFile；留空则跳过比对。

.EXAMPLE
    # 日常自检：用本机配置里的 DPAPI 口令 + 证书链
    pwsh -NoProfile -File tools/verify-backup.ps1

.EXAMPLE
    # 冷备演练：手机导出的 zip 解开后，指向里面的 p12 和口令 txt
    pwsh -NoProfile -File tools/verify-backup.ps1 `
        -P12Path D:\tmp\restore\release.p12 `
        -CertPath D:\tmp\restore\release.cer `
        -PwdFile D:\tmp\restore\keystore-password.txt
#>
[CmdletBinding()]
param(
    [string]$P12Path,
    [string]$CertPath,
    [string]$PwdFile,
    [switch]$PromptPassword,
    [string]$CompareWith = '',
    [string]$ConfigPath
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

function Resolve-ConfigPath {
    param([string]$Path)
    if ($Path) { return $Path }
    if ($env:LRC_RELEASE_CONFIG) { return $env:LRC_RELEASE_CONFIG }
    return (Join-Path $repoRoot 'tools/release-config.json')
}

$configFile = Resolve-ConfigPath -Path $ConfigPath
if (-not (Test-Path -LiteralPath $configFile)) { throw "找不到配置文件：$configFile" }
$config = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json

if (-not $P12Path) {
    if (-not $config.keystoreFile) { throw 'release-config.json 里没有 keystoreFile，请用 -P12Path 指定。' }
    $P12Path = $config.keystoreFile
}
if (-not $P12Path -or -not (Test-Path -LiteralPath $P12Path)) { throw "p12 不存在：$P12Path" }

# 证书链路径：显式参数 > 配置 > 与 p12 同目录的 .cer
if (-not $CertPath) {
    if ($config.appCertFile) { $CertPath = $config.appCertFile }
    else {
        $guess = Join-Path (Split-Path -Parent $P12Path) ((Split-Path -LeafBase $P12Path) + '.cer')
        if (Test-Path -LiteralPath $guess) { $CertPath = $guess }
    }
}

function Read-P12Password {
    param($Config, [string]$PlainFile, [switch]$Prompt)

    if ($env:LRC_KEY_PWD) { return $env:LRC_KEY_PWD }

    if ($Prompt) {
        $sec = Read-Host -Prompt '  密钥库口令' -AsSecureString
        return [pscredential]::new('x', $sec).GetNetworkCredential().Password
    }

    if ($PlainFile) {
        if (-not (Test-Path -LiteralPath $PlainFile)) { throw "口令文件不存在：$PlainFile" }
        return (Get-Content -LiteralPath $PlainFile -Raw).Trim()
    }

    if ($Config.keyPwdDpapi -and (Test-Path -LiteralPath $Config.keyPwdDpapi)) {
        $bytes = [IO.File]::ReadAllBytes($Config.keyPwdDpapi)
        try {
            $dec = [System.Security.Cryptography.ProtectedData]::Unprotect($bytes, $null, 1)
            return [Text.Encoding]::UTF8.GetString($dec).Trim()
        }
        catch {
            throw 'DPAPI 解密失败：该密文只能在加密它的同一台机器、同一账户下解开。请改用 -PwdFile 或 -PromptPassword。'
        }
    }

    throw '找不到口令来源：请用 -PwdFile / -PromptPassword，或设置 LRC_KEY_PWD。'
}

function Get-Fingerprint {
    param($Cert)
    $sha = [System.Security.Cryptography.SHA256]::HashData($Cert.RawData)
    return ([BitConverter]::ToString($sha)).Replace('-', ':')
}

function Get-PublicKeyBlob {
    param($Cert)
    return [Convert]::ToBase64String($Cert.PublicKey.ExportSubjectPublicKeyInfo())
}

# ---------------------------------------------------------------- 主流程
Write-Host ''
Write-Host '  轻录屏 · 发布密钥库备份校验' -ForegroundColor Cyan
Write-Host '  ------------------------------------' -ForegroundColor DarkGray

$pwd = Read-P12Password -Config $config -PlainFile $PwdFile -Prompt:$PromptPassword
if (-not $pwd) { throw '取到的口令为空。' }

$problems = @()

# --- 1. 打开密钥库
$col = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
try {
    $col.Import($P12Path, $pwd, [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::DefaultKeySet)
}
catch {
    Write-Host ("  密钥库  {0}" -f (Split-Path -Leaf $P12Path))
    Write-Host '  口令    错误 —— 无法打开这个库' -ForegroundColor Red
    Write-Host ''
    Write-Host '  结论    备份不可用' -ForegroundColor Red
    exit 1
}

$leaf = $col | Where-Object { $_.HasPrivateKey } | Select-Object -First 1
if (-not $leaf) { $leaf = $col | Select-Object -First 1 }

$fileSize = (Get-Item -LiteralPath $P12Path).Length
Write-Host ("  密钥库  {0}  ({1} 字节)" -f (Split-Path -Leaf $P12Path), $fileSize)
Write-Host '  口令    通过' -ForegroundColor Green

if ($leaf.HasPrivateKey) {
    Write-Host '  私钥    存在' -ForegroundColor Green
}
else {
    Write-Host '  私钥    缺失 —— 没有私钥的 p12 不能用来签名' -ForegroundColor Red
    $problems += '容器里没有私钥'
}

$p12Fp = Get-Fingerprint -Cert $leaf
Write-Host ("  内嵌证书 {0}" -f $leaf.Subject)
Write-Host '           （这是生成 CSR 时的占位自签名证书，不是发布证书，属正常现象）' -ForegroundColor DarkGray

# --- 2. 与主副本比对
if ($CompareWith -and (Test-Path -LiteralPath $CompareWith)) {
    $sameFile = ((Resolve-Path -LiteralPath $CompareWith).Path -eq (Resolve-Path -LiteralPath $P12Path).Path)
    if ($sameFile) {
        Write-Host '  比对    待校验的就是主副本本身，跳过' -ForegroundColor DarkGray
    }
    else {
        try {
            $cmpCol = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
            $cmpCol.Import($CompareWith, $pwd, [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::DefaultKeySet)
            $cmpLeaf = $cmpCol | Where-Object { $_.HasPrivateKey } | Select-Object -First 1
            if ($cmpLeaf -and (Get-Fingerprint -Cert $cmpLeaf) -eq $p12Fp) {
                Write-Host '  比对    与主副本是同一把钥匙' -ForegroundColor Green
            }
            else {
                Write-Host '  比对    与主副本不是同一把钥匙' -ForegroundColor Red
                $problems += '与主副本不是同一把钥匙'
            }
        }
        catch {
            Write-Host '  比对    跳过（基准副本打不开）' -ForegroundColor Yellow
        }
    }
}
else {
    Write-Host ("  比对    跳过（基准副本不存在：{0}）" -f $CompareWith) -ForegroundColor Yellow
}

# --- 3. 用 .cer 验证配对并读真正的有效期
Write-Host ''
if ($CertPath -and (Test-Path -LiteralPath $CertPath)) {
    $pem = [IO.File]::ReadAllText($CertPath)
    $blocks = [regex]::Matches($pem, '-----BEGIN CERTIFICATE-----[\s\S]*?-----END CERTIFICATE-----')
    if ($blocks.Count -eq 0) {
        Write-Host '  证书链  文件里没有找到任何 PEM 证书' -ForegroundColor Red
        $problems += '证书链文件无法解析'
    }
    else {
        $p12Pub = Get-PublicKeyBlob -Cert $leaf
        $matched = $null
        foreach ($b in $blocks) {
            $c = [System.Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPem($b.Value)
            if ((Get-PublicKeyBlob -Cert $c) -eq $p12Pub) { $matched = $c; break }
        }

        if ($matched) {
            $remain = [math]::Floor(($matched.NotAfter - (Get-Date)).TotalDays)
            $expireColor = if ($remain -lt 90) { 'Red' } elseif ($remain -lt 365) { 'Yellow' } else { 'Green' }

            Write-Host ("  发布证书 {0}" -f $matched.Subject)
            Write-Host ("  有效期   {0:yyyy-MM-dd} → {1:yyyy-MM-dd}   剩余 {2} 天" -f `
                $matched.NotBefore, $matched.NotAfter, $remain) -ForegroundColor $expireColor
            Write-Host ("  证书指纹 {0}" -f (Get-Fingerprint -Cert $matched))
            Write-Host '  配对    私钥与证书公钥一致' -ForegroundColor Green

            if ($remain -lt 0) { $problems += '发布证书已过期' }
            elseif ($remain -lt 90) { $problems += '发布证书 90 天内到期' }
        }
        else {
            Write-Host ("  配对    私有密钥与 {0} 里的任何证书都对不上" -f (Split-Path -Leaf $CertPath)) -ForegroundColor Red
            $problems += '私钥与证书链不配套'
        }
    }
}
else {
    Write-Host '  配对    跳过 —— 没有提供证书链，只验证了密钥库本身' -ForegroundColor Yellow
    Write-Host '           注意：这不等于这套材料能用，还必须验证它与 .cer 是否配套' -ForegroundColor Yellow
}

if ($problems.Count -gt 0 -and $problems -notmatch '发布证书 90 天内到期') {
    Write-Host ''
    Write-Host ('  结论    有问题：' + ($problems -join '；')) -ForegroundColor Red
    exit 1
}

Write-Host ''
if ($problems.Count -eq 0) {
    Write-Host '  结论    这份密钥库可用' -ForegroundColor Green
}
else {
    Write-Host ('  结论    能用，但要注意：' + ($problems -join '；')) -ForegroundColor Yellow
}
exit 0
