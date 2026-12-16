#Requires -Version 5.1
param(
    [int]$Port = 8787
)

Add-Type -AssemblyName System.Drawing
$scriptDir    = $PSScriptRoot
$coreCsPath   = Join-Path $scriptDir "Mo00ResidentCore.cs"
$glyphCsPath  = Join-Path $scriptDir "GlyphMatcher.cs"
$configPath   = Join-Path $scriptDir "mo00-config.json"
$rosterPath   = Join-Path $scriptDir "roster.json"
$versionPath  = Join-Path $scriptDir "version.json"
$webHtmlPath  = Join-Path $scriptDir "web\index.html"
$updateBase   = "https://raw.githubusercontent.com/Mux1r/mo00-resident-assign/main"
$script:AppVersion = "1.2.0"
$script:UpdateNote = ""

# ==================== 啟動時自動檢查 GitHub 更新（透過院內 Proxy，逾時 3 秒不卡住） ====================
function Invoke-AutoUpdate {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $proxyUrl = ""
        try {
            $inet = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
            if ($inet -and $inet.ProxyEnable -eq 1 -and $inet.ProxyServer) {
                $proxyUrl = [string]$inet.ProxyServer
                if ($proxyUrl -notmatch '^https?://') { $proxyUrl = "http://$proxyUrl" }
            }
        } catch {}

        $localVer = $null
        if (Test-Path $versionPath) {
            try { $localVer = (Get-Content -Path $versionPath -Raw -Encoding UTF8) | ConvertFrom-Json } catch {}
        }
        if ($localVer -and $localVer.appVersion) { $script:AppVersion = [string]$localVer.appVersion }

        $reqParams = @{ Uri = "$updateBase/version.json"; UseBasicParsing = $true; TimeoutSec = 3 }
        if ($proxyUrl) { $reqParams['Proxy'] = $proxyUrl }
        $resp = Invoke-WebRequest @reqParams
        $remoteVer = ($resp.Content | ConvertFrom-Json)
        if (-not $remoteVer -or -not $remoteVer.appVersion) { return }

        $needApp    = (-not $localVer) -or ($remoteVer.appVersion -ne $localVer.appVersion)
        $needRoster = (-not $localVer) -or ($remoteVer.rosterVersion -ne $localVer.rosterVersion)
        if (-not $needApp -and -not $needRoster) { return }

        $files = if ($remoteVer.files) { @($remoteVer.files) } else { @("web/index.html", "roster.json", "version.json") }
        foreach ($rel in $files) {
            $relNorm = $rel -replace '/', '\'
            $dest = Join-Path $scriptDir $relNorm
            $destDir = Split-Path -Parent $dest
            if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
            $dlParams = @{ Uri = "$updateBase/$rel"; UseBasicParsing = $true; TimeoutSec = 6 }
            if ($proxyUrl) { $dlParams['Proxy'] = $proxyUrl }
            $dl = Invoke-WebRequest @dlParams
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($dl.Content)
            if ($relNorm -like "*.ps1") {
                [System.IO.File]::WriteAllText($dest, $dl.Content, [System.Text.UTF8Encoding]::new($true))
            } else {
                [System.IO.File]::WriteAllBytes($dest, $bytes)
            }
        }

        $script:AppVersion = [string]$remoteVer.appVersion
        $script:UpdateNote = if ($needRoster) { "已自動更新至 v$($remoteVer.appVersion)（名單 $($remoteVer.rosterVersion)）" } else { "已自動更新至 v$($remoteVer.appVersion)" }

        # If roster version changed, sync team roster into local config automatically
        if ($needRoster -and (Test-Path $rosterPath) -and (Test-Path $configPath)) {
            try {
                $newRoster = (Get-Content -Path $rosterPath -Raw -Encoding UTF8) | ConvertFrom-Json
                $curCfg    = (Get-Content -Path $configPath -Raw -Encoding UTF8) | ConvertFrom-Json
                $curCfg.vsGroups  = $newRoster.vsGroups
                $curCfg.residents = $newRoster.residents
                if ($curCfg.PSObject.Properties['rosterVersion']) { $curCfg.rosterVersion = $newRoster.rosterVersion }
                else { $curCfg | Add-Member -NotePropertyName 'rosterVersion' -NotePropertyValue $newRoster.rosterVersion -Force }
                [System.IO.File]::WriteAllText($configPath, ($curCfg | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($true))
            } catch {}
        }
    } catch {
        # Offline or proxy unreachable: silently continue with local files
    }
}

Invoke-AutoUpdate

if (-not ([System.Management.Automation.PSTypeName]'Mo00ResidentTool.Win32Helper').Type) {
    Add-Type -Path @($glyphCsPath, $coreCsPath) -ReferencedAssemblies @("System.Drawing")
}
[void][Mo00ResidentTool.Win32Helper]::SetProcessDPIAware()

# Single-instance check: if already running on this port, just exit cleanly
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, "Local\Mo00WebUi_Port_$Port", [ref]$createdNew)
if (-not $createdNew) {
    $mutex.Dispose()
    exit 0
}

function Get-DefaultConfig {
    if (Test-Path $rosterPath) {
        try {
            $r = (Get-Content -Path $rosterPath -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($r -and $r.vsGroups -and $r.residents) {
                return [ordered]@{
                    rosterVersion = [string]$r.rosterVersion
                    vsGroups      = $r.vsGroups
                    residents     = $r.residents
                    keepExisting  = $true
                    fillMode      = "name"
                    delayMs       = 320
                }
            }
        } catch {}
    }
    return [ordered]@{
        rosterVersion = "2026.12"
        vsGroups = @(
            [ordered]@{ id = "G1"; label = "蔡青劭 / 高永銘"; doctors = @("蔡青劭", "高永銘"); assignedR = "潘昌佑" },
            [ordered]@{ id = "G2"; label = "張紘䪸 / 朱繡棟"; doctors = @("張紘䪸", "張紘", "張紘民", "朱繡棟"); assignedR = "林孟鈞" },
            [ordered]@{ id = "G3"; label = "陳忠雄 / 江榮山 / 柯敏正"; doctors = @("陳忠雄", "江榮山", "柯敏正"); assignedR = "黃梓宸" },
            [ordered]@{ id = "G4"; label = "陳世偉 / 黎瓊柱"; doctors = @("陳世偉", "黎瓊柱"); assignedR = "林挺申" }
        )
        residents = @(
            [ordered]@{ rank = "R1"; name = "潘昌佑"; priority = $true;  minCount = 7; maxCount = 10; enabled = $true },
            [ordered]@{ rank = "R2"; name = "黃梓宸"; priority = $true;  minCount = 7; maxCount = 10; enabled = $true },
            [ordered]@{ rank = "R3"; name = "林挺申"; priority = $true;  minCount = 7; maxCount = 10; enabled = $true },
            [ordered]@{ rank = "R4"; name = "林孟鈞"; priority = $false; minCount = 0; maxCount = 10; enabled = $true },
            [ordered]@{ rank = "R5"; name = "洪于婷"; priority = $false; minCount = 0; maxCount = 10; enabled = $true }
        )
        keepExisting = $true
        fillMode     = "name"
        delayMs      = 320
    }
}

function Normalize-VsDisplay([string]$raw) {
    $t = ($raw -replace '\s+', '').Trim()
    if (-not $t) { return "" }
    if ($t -like "張紘*") { return "張紘䪸" }
    return $t
}

function Load-AppConfig {
    if (Test-Path $configPath) {
        try {
            $obj = (Get-Content -Path $configPath -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($obj -and $obj.vsGroups -and $obj.residents) {
                # Auto-upgrade old 張紘民 label/doctors to 張紘䪸
                foreach ($g in $obj.vsGroups) {
                    if ($g.id -eq "G2") {
                        $g.label = "張紘䪸 / 朱繡棟"
                        $g.doctors = @("張紘䪸", "張紘", "張紘民", "朱繡棟")
                    } elseif ($g.label -match '^組\d+\s*\((.+)\)$') {
                        $g.label = $Matches[1] -replace '/', ' / '
                    }
                }
                for ($i = 0; $i -lt $obj.residents.Count; $i++) {
                    $r = $obj.residents[$i]
                    if (-not $r.PSObject.Properties['rank'] -or -not $r.rank) {
                        $r | Add-Member -NotePropertyName 'rank' -NotePropertyValue "R$($i+1)" -Force
                    }
                }
                return $obj
            }
        } catch {}
    }
    return Get-DefaultConfig
}

function Save-AppConfig($cfg) {
    $json = $cfg | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText($configPath, $json, [System.Text.UTF8Encoding]::new($true))
}

function Match-KnownName([string]$ocrText, [string[]]$candidates) {
    $t = ($ocrText -replace '\s+', '').Trim()
    if (-not $t) { return "" }
    if ($t -like "張紘*") { return "張紘䪸" }
    foreach ($cand in $candidates) {
        if (-not $cand) { continue }
        if ($t -eq $cand -or $cand.Contains($t) -or $t.Contains($cand)) { return (Normalize-VsDisplay $cand) }
    }
    $best = ""; $bestScore = 0
    foreach ($cand in $candidates) {
        if (-not $cand) { continue }
        $score = 0
        foreach ($ch in $cand.ToCharArray()) { if ($t.IndexOf($ch) -ge 0) { $score++ } }
        if ($score -gt $bestScore) { $bestScore = $score; $best = $cand }
    }
    if ($bestScore -ge 2 -or ($bestScore -eq 1 -and $t.Length -le 2)) { return (Normalize-VsDisplay $best) }
    return $t
}

$script:Cfg = Load-AppConfig
$script:LastScan = $null

function Invoke-ScanMo00($cfg) {
    $gridInfo = [Mo00ResidentTool.Win32Helper]::FindMo00Grid()
    if ($null -eq $gridInfo) {
        throw "找不到開啟中的「住院醫囑系統 - [住院醫師照顧記錄]」視窗，請先在 MO00 點開該畫面。"
    }
    $rp = 0; $cp = 0; $sc = 3
    $rawRows = [Mo00ResidentTool.Win32Helper]::DetectGridAndPrepareOcrSheet($gridInfo, "", [ref]$rp, [ref]$cp, [ref]$sc)
    if ($rawRows.Count -eq 0) {
        throw "偵測不到「照顧記錄」表格資料列，請確認視窗未最小化且已查出病患。"
    }

    $allVs = @()
    foreach ($g in $cfg.vsGroups) { $allVs += @($g.doctors) }
    $allRs = @($cfg.residents | Where-Object { $_.name } | ForEach-Object { $_.name })

    $rows = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $rawRows.Count; $i++) {
        $rr = $rawRows[$i]
        $vs = Match-KnownName $rr.ExactVs $allVs
        $curR = ""
        if ($rr.ResidentHasInk) {
            $curR = Match-KnownName $rr.ExactResident $allRs
            if (-not $curR) { $curR = "(已掛名)" }
        }
        [void]$rows.Add([PSCustomObject]@{
            RowNum    = $i + 1
            ClickX    = $rr.ClickX
            ClickY    = $rr.ClickY
            VS        = $vs
            CurrentR  = $curR
            AssignedR = ""
            Status    = ""
        })
    }

    $script:LastScan = [PSCustomObject]@{
        GridInfo = $gridInfo
        Rows     = $rows
    }
}

function Build-AllocationResult($cfg) {
    if ($null -eq $script:LastScan) {
        return [ordered]@{ scanned = $false; totalRows = 0; toFillCount = 0; summary = @() }
    }
    $rows = $script:LastScan.Rows
    $activeRs = @($cfg.residents | Where-Object { $_.enabled -and -not [string]::IsNullOrWhiteSpace($_.name) })
    $rByName = @{}; $counts = @{}
    foreach ($r in $activeRs) { $rByName[$r.name] = $r; $counts[$r.name] = 0 }

    $vsToR = @{}
    foreach ($g in $cfg.vsGroups) {
        foreach ($doc in $g.doctors) {
            if ($doc) {
                $vsToR[(Normalize-VsDisplay $doc)] = [string]$g.assignedR
                $vsToR[$doc.Trim()] = [string]$g.assignedR
            }
        }
    }

    $pool = New-Object System.Collections.ArrayList
    foreach ($row in $rows) {
        $row.AssignedR = ""; $row.Status = ""
        if ($cfg.keepExisting -and -not [string]::IsNullOrWhiteSpace($row.CurrentR)) {
            $row.Status = "保留既有"
            if ($counts.ContainsKey($row.CurrentR)) { $counts[$row.CurrentR]++ }
        } else {
            [void]$pool.Add($row)
        }
    }

    $priorityRs    = @($activeRs | Where-Object { $_.priority })
    $nonPriorityRs = @($activeRs | Where-Object { -not $_.priority })

    # Round 1: Priority Rs get mapped VS group patients (up to maxCount)
    $rem1 = New-Object System.Collections.ArrayList
    foreach ($row in $pool) {
        $mappedR = $vsToR[$row.VS]
        if ($mappedR -and $rByName.ContainsKey($mappedR) -and $rByName[$mappedR].priority) {
            if ($counts[$mappedR] -lt [int]$rByName[$mappedR].maxCount) {
                $row.AssignedR = $mappedR; $row.Status = "對應VS"; $counts[$mappedR]++; continue
            }
        }
        [void]$rem1.Add($row)
    }

    # Round 2: Fill Priority Rs below minCount (lowest count first)
    $rem2 = New-Object System.Collections.ArrayList
    foreach ($row in $rem1) {
        $needy = @($priorityRs | Where-Object { $counts[$_.name] -lt [int]$_.minCount -and $counts[$_.name] -lt [int]$_.maxCount } | Sort-Object { $counts[$_.name] })
        if ($needy.Count -gt 0) {
            $pick = $needy[0]
            $row.AssignedR = $pick.name; $row.Status = "補滿下限"; $counts[$pick.name]++
        } else {
            [void]$rem2.Add($row)
        }
    }

    # Round 3: Remaining -> Non-priority Rs (mapped VS first, then any)
    $rem3 = New-Object System.Collections.ArrayList
    foreach ($row in $rem2) {
        $mappedR = $vsToR[$row.VS]
        if ($mappedR -and $rByName.ContainsKey($mappedR) -and (-not $rByName[$mappedR].priority)) {
            if ($counts[$mappedR] -lt [int]$rByName[$mappedR].maxCount) {
                $row.AssignedR = $mappedR; $row.Status = "對應VS(候補)"; $counts[$mappedR]++; continue
            }
        }
        [void]$rem3.Add($row)
    }
    $rem4 = New-Object System.Collections.ArrayList
    foreach ($row in $rem3) {
        $avail = @($nonPriorityRs | Where-Object { $counts[$_.name] -lt [int]$_.maxCount } | Sort-Object { $counts[$_.name] })
        if ($avail.Count -gt 0) {
            $pick = $avail[0]
            $row.AssignedR = $pick.name; $row.Status = "空位候補"; $counts[$pick.name]++
        } else {
            [void]$rem4.Add($row)
        }
    }

    # Round 4: Overflow back to Priority Rs below maxCount
    foreach ($row in $rem4) {
        $avail = @($priorityRs | Where-Object { $counts[$_.name] -lt [int]$_.maxCount } | Sort-Object { $counts[$_.name] })
        if ($avail.Count -gt 0) {
            $pick = $avail[0]
            $row.AssignedR = $pick.name; $row.Status = "餘額分配"; $counts[$pick.name]++
        } else {
            $row.Status = "皆達上限"
        }
    }

    # Build per-R summary with VS breakdown
    $summary = New-Object System.Collections.ArrayList
    $toFill = 0
    $existMap = @{}; $addMap = @{}; $vsBreak = @{}
    foreach ($r in $activeRs) { $existMap[$r.name] = 0; $addMap[$r.name] = 0; $vsBreak[$r.name] = @{} }

    foreach ($row in $rows) {
        $owner = ""
        if ($row.AssignedR) {
            $toFill++
            $owner = $row.AssignedR
            if ($addMap.ContainsKey($owner)) { $addMap[$owner]++ }
        } elseif ($row.CurrentR -and $existMap.ContainsKey($row.CurrentR)) {
            $owner = $row.CurrentR
            $existMap[$owner]++
        }
        if ($owner -and $vsBreak.ContainsKey($owner)) {
            $vn = if ($row.VS) { $row.VS } else { "未知VS" }
            if (-not $vsBreak[$owner].ContainsKey($vn)) { $vsBreak[$owner][$vn] = 0 }
            $vsBreak[$owner][$vn]++
        }
    }

    foreach ($r in $activeRs) {
        $ex = $existMap[$r.name]; $ad = $addMap[$r.name]; $tot = $ex + $ad
        $vsList = @($vsBreak[$r.name].GetEnumerator() | Sort-Object Value -Descending | ForEach-Object {
            [ordered]@{ vs = $_.Name; count = $_.Value }
        })
        [void]$summary.Add([ordered]@{
            rank      = [string]$r.rank
            name      = [string]$r.name
            code      = [string]$r.code
            priority  = [bool]$r.priority
            minCount  = [int]$r.minCount
            maxCount  = [int]$r.maxCount
            existing  = $ex
            added     = $ad
            total     = $tot
            shortage  = ([bool]$r.priority -and $tot -lt [int]$r.minCount)
            vsCounts  = $vsList
        })
    }

    return [ordered]@{
        scanned     = $true
        totalRows   = $rows.Count
        toFillCount = $toFill
        summary     = $summary
    }
}

# ==================== Minimal HTTP/1.1 Server (127.0.0.1 only) ====================
function Send-HttpResponse($stream, [int]$status, [string]$statusText, [string]$contentType, [byte[]]$bodyBytes) {
    $header = "HTTP/1.1 $status $statusText`r`nContent-Type: $contentType`r`nContent-Length: $($bodyBytes.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
    $hBytes = [System.Text.Encoding]::ASCII.GetBytes($header)
    $stream.Write($hBytes, 0, $hBytes.Length)
    if ($bodyBytes.Length -gt 0) { $stream.Write($bodyBytes, 0, $bodyBytes.Length) }
    $stream.Flush()
}

function Send-Json($stream, [int]$status, $obj) {
    $json = $obj | ConvertTo-Json -Depth 8 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $st = if ($status -eq 200) { "OK" } elseif ($status -eq 400) { "Bad Request" } else { "Internal Server Error" }
    Send-HttpResponse $stream $status $st "application/json; charset=utf-8" $bytes
}

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Any, $Port)
$listener.Start()

try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $client.ReceiveTimeout = 5000
            $ns = $client.GetStream()
            $buf = New-Object byte[] 65536
            $read = $ns.Read($buf, 0, $buf.Length)
            if ($read -le 0) { continue }
            $rawReq = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read)
            $splitIdx = $rawReq.IndexOf("`r`n`r`n")
            $headStr = if ($splitIdx -ge 0) { $rawReq.Substring(0, $splitIdx) } else { $rawReq }
            $bodyStr = if ($splitIdx -ge 0) { $rawReq.Substring($splitIdx + 4) } else { "" }

            # Read remaining body if Content-Length exceeds first packet
            $clMatch = [regex]::Match($headStr, 'Content-Length:\s*(\d+)', 'IgnoreCase')
            if ($clMatch.Success) {
                $cl = [int]$clMatch.Groups[1].Value
                $bodyBytesRead = [System.Text.Encoding]::UTF8.GetByteCount($bodyStr)
                while ($bodyBytesRead -lt $cl) {
                    $more = $ns.Read($buf, 0, $buf.Length)
                    if ($more -le 0) { break }
                    $bodyStr += [System.Text.Encoding]::UTF8.GetString($buf, 0, $more)
                    $bodyBytesRead += $more
                }
            }

            $firstLine = ($headStr -split "`r`n")[0]
            $parts = $firstLine -split ' '
            $method = $parts[0]
            $path = ($parts[1] -split '\?')[0]

            if ($method -eq "GET" -and ($path -eq "/" -or $path -eq "/index.html")) {
                $htmlBytes = [System.IO.File]::ReadAllBytes($webHtmlPath)
                Send-HttpResponse $ns 200 "OK" "text/html; charset=utf-8" $htmlBytes
            }
            elseif ($method -eq "GET" -and $path -eq "/api/config") {
                Send-Json $ns 200 ([ordered]@{
                    config     = $script:Cfg
                    appVersion = $script:AppVersion
                    updateNote = $script:UpdateNote
                })
            }
            elseif ($method -eq "POST" -and $path -eq "/api/config") {
                $nextCfg = $bodyStr | ConvertFrom-Json
                $script:Cfg = $nextCfg
                Save-AppConfig $script:Cfg
                $res = Build-AllocationResult $script:Cfg
                Send-Json $ns 200 ([ordered]@{ ok = $true; result = $res })
            }
            elseif ($method -eq "POST" -and $path -eq "/api/scan") {
                if ($bodyStr.Trim()) {
                    $script:Cfg = $bodyStr | ConvertFrom-Json
                    Save-AppConfig $script:Cfg
                }
                try {
                    Invoke-ScanMo00 $script:Cfg
                    $res = Build-AllocationResult $script:Cfg
                    Send-Json $ns 200 ([ordered]@{ ok = $true; result = $res })
                } catch {
                    Send-Json $ns 400 ([ordered]@{ ok = $false; error = $_.Exception.Message })
                }
            }
            elseif ($method -eq "POST" -and $path -eq "/api/execute") {
                if ($null -eq $script:LastScan) {
                    Send-Json $ns 400 ([ordered]@{ ok = $false; error = "請先執行「讀取 MO00 並試算」" })
                } else {
                    $targets = @($script:LastScan.Rows | Where-Object { -not [string]::IsNullOrWhiteSpace($_.AssignedR) })
                    if ($targets.Count -eq 0) {
                        Send-Json $ns 200 ([ordered]@{ ok = $true; done = 0; total = 0; aborted = $false })
                    } else {
                        $rCodeMap = @{}
                        foreach ($r in $script:Cfg.residents) { if ($r.name) { $rCodeMap[$r.name] = $r.code } }
                        $fresh = [Mo00ResidentTool.Win32Helper]::FindMo00Grid()
                        $dx = if ($fresh) { $fresh.FormLeft - $script:LastScan.GridInfo.FormLeft } else { 0 }
                        $dy = if ($fresh) { $fresh.FormTop  - $script:LastScan.GridInfo.FormTop  } else { 0 }
                        $mainHwnd = if ($fresh) { $fresh.MainHwnd } else { $script:LastScan.GridInfo.MainHwnd }

                        $xs = [int[]]@($targets | ForEach-Object { [int]($_.ClickX + $dx) })
                        $ys = [int[]]@($targets | ForEach-Object { [int]($_.ClickY + $dy) })
                        $vals = [string[]]@($targets | ForEach-Object {
                            if ($script:Cfg.fillMode -eq "code" -and $rCodeMap[$_.AssignedR]) { $rCodeMap[$_.AssignedR] } else { $_.AssignedR }
                        })
                        $aborted = $false
                        $done = [Mo00ResidentTool.Win32Helper]::FillCells($mainHwnd, $xs, $ys, $vals, [int]$script:Cfg.delayMs, [ref]$aborted)
                        Send-Json $ns 200 ([ordered]@{ ok = $true; done = $done; total = $targets.Count; aborted = $aborted })
                    }
                }
            }
            elseif ($method -eq "POST" -and $path -eq "/api/shutdown") {
                Send-Json $ns 200 ([ordered]@{ ok = $true })
                break
            }
            else {
                Send-HttpResponse $ns 404 "Not Found" "text/plain" ([System.Text.Encoding]::ASCII.GetBytes("Not Found"))
            }
        } catch {
            try { Send-Json $ns 500 ([ordered]@{ ok = $false; error = $_.Exception.Message }) } catch {}
        } finally {
            $client.Close()
        }
    }
} finally {
    $listener.Stop()
    try { $mutex.ReleaseMutex() } catch {}
    $mutex.Dispose()
}
