#Requires -Version 5.1
<#
.SYNOPSIS
    轻录屏 · 渠道包打包（无签名）

.DESCRIPTION
    交互式选择发布通道（rel / beta / exp），换上对应的应用图标，
    跑一次 assembleApp，把 unsigned 包按约定命名放进 dist/。

    产物命名：app-lr-<通道>-<yymmdd-hhmmss>-unsigned.app
    拿到后直接用 DevEco 的一键签名流程签名安装即可。

    构建时会临时移除 build-profile 里的 signingConfig：
    我们只需要 unsigned 包，跳过签名既快又能避开签名配置本身的问题。

.PARAMETER Channel
    跳过交互直接指定通道：rel / beta / exp

.EXAMPLE
    .\tools\package-channel.ps1
    .\tools\package-channel.ps1 -Channel beta
#>
[CmdletBinding()]
param(
    [ValidateSet('rel', 'beta', 'exp')]
    [string]$Channel
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------- 路径
$toolsDir = $PSScriptRoot
$root     = Split-Path -Parent $toolsDir
# 图标是设计资产，统一放在 design/icon 下（不再放 tools 里）：
#   design/icon/layered/  分层源，打包时替换进 AppScope / entry 的 media
#   design/icon/png/      三套成品单图，给上架和宣传用
$iconDir  = Join-Path $root 'design\icon\layered'
$distDir  = Join-Path $root 'dist'
$hvigor   = 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat'
$profile  = Join-Path $root 'build-profile.json5'
$outDir   = Join-Path $root 'build\outputs\default'

# 应用图标分别登记在 AppScope（应用级）与 entry（模块级），两处必须同时替换，
# 否则会出现「桌面图标变了、最近任务里还是旧图」。
$mediaDirs = @(
    (Join-Path $root 'AppScope\resources\base\media'),
    (Join-Path $root 'entry\src\main\resources\base\media')
)

$channels = [ordered]@{
    '1' = @{ Key = 'rel';  Label = '正式版'; Icon = 'foreground-release.png' }
    '2' = @{ Key = 'beta'; Label = '公测版'; Icon = 'foreground-beta.png'    }
    '3' = @{ Key = 'exp';  Label = '实验版'; Icon = 'foreground-exp.png'     }
}

# ---------------------------------------------------------------- 选择通道
if (-not $Channel) {
    Write-Host ''
    Write-Host '  轻录屏 · 渠道包打包' -ForegroundColor Cyan
    Write-Host '  ------------------------------------' -ForegroundColor DarkGray
    foreach ($k in $channels.Keys) {
        Write-Host ("    [{0}] {1,-5} {2}" -f $k, $channels[$k].Key, $channels[$k].Label)
    }
    Write-Host ''
    do {
        $pick = Read-Host '  请输入序号 (1-3)'
    } while (-not $channels.Contains($pick))
    $Channel = $channels[$pick].Key
}

$spec = $null
foreach ($k in $channels.Keys) {
    if ($channels[$k].Key -eq $Channel) { $spec = $channels[$k]; break }
}
if (-not $spec) { throw "未知通道: $Channel" }

$iconPath = Join-Path $iconDir $spec.Icon
if (-not (Test-Path -LiteralPath $iconPath)) {
    throw "缺少图标 $iconPath，请先运行: python tools/gen-channel-icons.py"
}
if (-not (Test-Path -LiteralPath $profile)) { throw "找不到 $profile" }

Write-Host ''
Write-Host ("  通道：{0}（{1}）" -f $spec.Key, $spec.Label) -ForegroundColor Cyan

# ---------------------------------------------------------------- 备份现场
$iconBackup = @{}
foreach ($dir in $mediaDirs) {
    $file = Join-Path $dir 'foreground.png'
    if (-not (Test-Path -LiteralPath $file)) { throw "找不到 $file" }
    $iconBackup[$file] = [System.IO.File]::ReadAllBytes($file)
}
$profileBackup = [System.IO.File]::ReadAllBytes($profile)

try {
    # ------------------------------------------------ 替换图标
    foreach ($dir in $mediaDirs) {
        Copy-Item -LiteralPath $iconPath -Destination (Join-Path $dir 'foreground.png') -Force
    }
    Write-Host '  图标已切换' -ForegroundColor DarkGray

    # ------------------------------------------------ 摘掉签名配置
    $text = [System.IO.File]::ReadAllText($profile)
    $pattern = '(\r?\n\s*"signingConfig"\s*:\s*"default",)'
    $hits = [regex]::Matches($text, $pattern)
    if ($hits.Count -gt 1) {
        throw "build-profile.json5 里 signingConfig 的定位结果异常（命中 $($hits.Count) 处），已中止，未做任何修改。"
    }
    if ($hits.Count -eq 0) {
        # 工程本来就没有签名配置（signingConfigs 为空、products 未引用），
        # 产物天生就是 unsigned，不需要摘，继续走构建。
        Write-Host '  build-profile 无 signingConfig，跳过摘除' -ForegroundColor DarkGray
    }
    else {
        $text = [regex]::Replace($text, $pattern, '', 1)
        [System.IO.File]::WriteAllText($profile, $text, (New-Object System.Text.UTF8Encoding($false)))
    }

    # 清掉旧产物：既避免拿到上一次的包，也避免 hvigor 在删除旧文件时卡住。
    # .app 在项目根 build 下，.hap 在模块 build 下——SignHap 会去删旧的
    # entry-default-signed.hap，留着它会让构建在签名阶段报「Failed to delete the file」。
    $cleanDirs = @(
        (Join-Path $root 'build\outputs\default'),
        (Join-Path $root 'entry\build\default\outputs\default')
    )
    foreach ($dir in $cleanDirs) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($ext in @('*.app', '*.hap')) {
            # 递归：hap 除了在 outputs/default 下，PackageApp 还会用到
            # outputs/default/app/ 里的副本
            Get-ChildItem -LiteralPath $dir -Filter $ext -File -Recurse -ErrorAction SilentlyContinue |
                ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
        }
    }

    # ------------------------------------------------ 编译
    # 这三个路径缺一不可：
    #   DEVECO_SDK_HOME  找 SDK / native 工具链
    #   JAVA_HOME        打包阶段要 spawn java
    #   NODE_HOME        **关键**：hvigorw.bat 没设它时会退回 PATH 里的系统 node，
    #                    而 hvigor 依赖 node 24 的行为；系统若装了 node 26，
    #                    native 构建会报 "The property 'options.recursive' is no longer
    #                    supported"（fs.rmdir 的老参数已被移除）。Deveco IDE 会自己设，
    #                    脚本必须手动设，否则「IDE 能编、脚本编不过」。
    $sdkNativeBin = 'C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\native\build-tools\cmake\bin'
    $env:DEVECO_SDK_HOME = 'C:\Program Files\Huawei\DevEco Studio\sdk'
    $env:JAVA_HOME      = 'C:\Program Files\Huawei\DevEco Studio\jbr'
    $env:NODE_HOME      = 'C:\Program Files\Huawei\DevEco Studio\tools\node'
    $env:PATH           = "$env:JAVA_HOME\bin;$env:NODE_HOME;$sdkNativeBin;$env:PATH"

    Write-Host '  正在构建（release，跳过签名）…' -ForegroundColor DarkGray
    Push-Location $root
    try {
        & $hvigor assembleApp --no-daemon -p product=default -p buildMode=release | Out-Host
    }
    finally {
        Pop-Location
    }

    # ------------------------------------------------ 取产物
    # 以「产物是否存在」为准，不解析日志：PowerShell 5.1 下 2>&1 会把成功也标成失败
    $unsigned = Get-ChildItem -LiteralPath $outDir -Filter '*-unsigned.app' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $unsigned) {
        throw "构建结束但没找到 unsigned 包（$outDir），请查看上方构建输出。"
    }

    # ------------------------------------------------ 命名并归档
    $stamp = Get-Date -Format 'yyMMdd-HHmmss'
    $name  = "app-lr-$Channel-$stamp-unsigned.app"
    New-Item -ItemType Directory -Force -Path $distDir | Out-Null
    $dest = Join-Path $distDir $name
    Copy-Item -LiteralPath $unsigned.FullName -Destination $dest -Force

    $sizeMb = [math]::Round((Get-Item -LiteralPath $dest).Length / 1MB, 2)

    Write-Host ''
    Write-Host '  打包完成' -ForegroundColor Green
    Write-Host ("  通道  {0} / {1}" -f $spec.Key, $spec.Label)
    Write-Host ("  产物  {0}" -f $dest)
    Write-Host ("  大小  {0} MB" -f $sizeMb)
    Write-Host '  下一步：用 DevEco 的签名工具给这个包签名后安装。'
    Write-Host ''
}
finally {
    # 无论成功、失败还是 Ctrl+C，都把图标和 build-profile 还原，
    # 免得把渠道图标或缺失的签名配置留在工作区
    foreach ($file in $iconBackup.Keys) {
        [System.IO.File]::WriteAllBytes($file, $iconBackup[$file])
    }
    [System.IO.File]::WriteAllBytes($profile, $profileBackup)
    Write-Host '  已还原图标与 build-profile' -ForegroundColor DarkGray
}
