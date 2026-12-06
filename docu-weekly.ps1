param(
    [int]$Days = 7,
    [switch]$NoSend
)
$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$now = Get-Date
$since = $now.AddDays(-$Days)
$UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36"

# ---------- 源 1：B站 纪录片分区 最新投稿 ----------
$biItems = @()
try {
    $u = "https://api.bilibili.com/x/web-interface/newlist?rid=177&ps=50&pn=1"
    $r = Invoke-WebRequest -Uri $u -TimeoutSec 30 -Headers @{ "User-Agent" = $UA; "Referer" = "https://www.bilibili.com" }
    $j = $r.Content | ConvertFrom-Json
    foreach ($a in $j.data.archives) {
        $pd = [DateTimeOffset]::FromUnixTimeSeconds([int64]$a.pubdate).LocalDateTime
        if ($pd -lt $since) { continue }
        if ([int]$a.duration -lt 480) { continue }
        $biItems += [pscustomobject]@{
            Title  = $a.title
            Source = "B站 · " + $a.owner.name
            Date   = $pd
            Length = "{0}分钟" -f [math]::Round([int]$a.duration / 60)
            Link   = "https://www.bilibili.com/video/" + $a.bvid
            Desc   = ($a.desc -replace "\s+", " ").Trim()
        }
    }
} catch {
    Write-Warning ("B站源失败: " + $_.Exception.Message)
}

# ---------- 源 2：中国纪录片网 首页文章 ----------
$dcItems = @()
try {
    $r = Invoke-WebRequest -Uri "http://www.docuchina.cn/" -TimeoutSec 30 -Headers @{ "User-Agent" = $UA }
    $seen = @{}
    foreach ($m in [regex]::Matches($r.Content, '<a[^>]+href="(http://www\.docuchina\.cn/(\d{4})/(\d{2})/(\d{2})/[^"]+)"[^>]*>([^<]{6,60})</a>')) {
        $link = $m.Groups[1].Value
        $title = $m.Groups[5].Value.Trim()
        $d = $null
        try { $d = [datetime]::ParseExact(($m.Groups[2].Value + "-" + $m.Groups[3].Value + "-" + $m.Groups[4].Value), "yyyy-MM-dd", $null) } catch { continue }
        if ($d -lt $since.Date) { continue }
        if ($seen.ContainsKey($link)) { continue }
        $seen[$link] = $true
        $dcItems += [pscustomobject]@{
            Title  = $title
            Source = "中国纪录片网"
            Date   = $d
            Length = ""
            Link   = $link
            Desc   = ""
        }
    }
} catch {
    Write-Warning ("纪录片网源失败: " + $_.Exception.Message)
}

$all = @($biItems + $dcItems) | Sort-Object Date -Descending

function Fmt-One([int]$i, $it) {
    $line = "$i. **$($it.Title)**"
    $meta = @()
    $meta += $it.Source
    if ($it.Length) { $meta += $it.Length }
    $meta += $it.Date.ToString("MM-dd")
    $line += "`n" + ($meta -join " · ")
    $line += "`n[" + $(if ($it.Source -like "B站*") { "观看" } else { "阅读" }) + "](" + $it.Link + ")"
    return $line
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("**纪录片更新周报｜" + $since.ToString("MM-dd") + " 至 " + $now.ToString("MM-dd") + "**")
[void]$sb.AppendLine("")
[void]$sb.AppendLine("共 " + $all.Count + " 条（B站纪录片分区 " + $biItems.Count + " 条 · 纪录片网资讯 " + $dcItems.Count + " 条）")
[void]$sb.AppendLine("")
$i = 1
foreach ($it in $all) { [void]$sb.AppendLine((Fmt-One $i $it)); [void]$sb.AppendLine(""); $i++ }
if ($all.Count -eq 0) { [void]$sb.AppendLine("本周没有检测到新条目。") }

$md = $sb.ToString()
$outFile = Join-Path $PSScriptRoot "docu-weekly-latest.md"
[System.IO.File]::WriteAllText($outFile, $md, (New-Object System.Text.UTF8Encoding($false)))

Write-Output $md
Write-Output ("--- 已保存: " + $outFile)

if (-not $NoSend) {
    $lark = "C:\Users\Administrator\AppData\Local\Doubao\User Data\Default\sandbox_envs_dir\envs\a79b3064-f961-4a2a-aa33-c2a7a323bd58\override_dlcs\lark-cli.exe"
    if (Test-Path -LiteralPath $lark) {
        & $lark im +messages-send --user-id "ou_6b126eebef9a1d9b3df7251473655fda" --markdown "@$outFile" --idempotency-key ("docu-" + $now.ToString("yyyyMMdd")) 2>&1 | Select-Object -First 12
    } else {
        Write-Warning "未找到 lark-cli，跳过推送"
    }
}