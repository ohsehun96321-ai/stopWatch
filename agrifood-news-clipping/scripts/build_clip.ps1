# build_clip.ps1 — TSV → 엑셀(xlsx) + 마크다운
# TSV 열: 구분 키워드 제목 요약 매체 게재(KST) 링크 [보도건수] [성격]
#   - 구분: 자사·계열사 / 경쟁·관련사 / 정부·정책 / 축산·식품 업황 / 증시·거시 / 참고(기간 밖 자사)
#   - 보도건수(선택): 같은 기사를 실은 매체 수. 2 이상이면 "N개 매체"로 표시
#   - 성격(선택, 자사 기사용): 주가·시황 / 사업·제품 / 실적·재무 / 지배구조·인사 / 사고·논란 / 기타
# -Summary: 오늘의 3줄 요약. 줄 사이를 "|" 로 구분
# -MarketTsv : market_compare.ps1 결과 파일 (전일·전월·YTD·전년 비교표)
# -MarketHist: market_compare.ps1 -HistOut 파일 (올해 추이 그래프용, 선택)
# -Market : 비교 데이터가 없는 추가 지표(예: 국제유가). "이름=값" 을 "|" 로 구분
param([string]$Tsv, [string]$Xlsx, [string]$Md, [string]$Title, [string]$Period,
      [string]$NoNews, [string]$Note, [string]$Summary = '', [string]$Source = 'Daum·네이트·구글 뉴스·빙',
      [string]$Market = '', [string]$MarketTsv = '', [string]$MarketHist = '')

$AlertPattern = '조류인플루엔자|조류독감|고병원성|구제역|돼지열병|아프리카돼지열병|ASF|럼피스킨|살처분'
$RefGroup = '참고(기간 밖 자사)'
$rows = Get-Content -LiteralPath $Tsv -Encoding UTF8 | Where-Object { $_.Trim() -ne '' }
$data = @($rows | Select-Object -Skip 1 | ForEach-Object {
  $c = $_.Split("`t")
  [pscustomobject]@{
    Group = $c[0]; Kw = $c[1]; Title = $c[2]; Sum = $c[3]; Press = $c[4]; Time = $c[5]; Url = $c[6]
    Count = $(if ($c.Count -gt 7 -and $c[7] -match '^\d+$') { [int]$c[7] } else { 0 })
    Tag   = $(if ($c.Count -gt 8) { $c[8].Trim() } else { '' })
    Alert = (($c[2] + ' ' + $c[3]) -match $AlertPattern)
  }
})
$main = @($data | Where-Object { $_.Group -ne $RefGroup })
$summaryLines = @($Summary.Split('|') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
$cmp = @(); if ($MarketTsv -and (Test-Path -LiteralPath $MarketTsv)) { $cmp = @(Get-Content -LiteralPath $MarketTsv -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $c = $_.Split("`t"); while ($c.Count -lt 12) { $c += '' }; [pscustomobject]@{ G=$c[0]; N=$c[1]; D=$c[2]; V=$c[3]; P=$c[4]; PR=$c[5]; M=$c[6]; MR=$c[7]; Y=$c[8]; YR=$c[9]; S=$c[10]; SR=$c[11] } }) }
function PctTxt($x) { if ($x -eq '' -or $null -eq $x) { return '' }; $v = [double]::Parse($x, [cultureinfo]::InvariantCulture); '{0}{1:N2}%' -f $(if ($v -gt 0) { '+' } else { '' }), $v }
$marketItems = @($Market.Split('|') | Where-Object { $_ -match '=' } | ForEach-Object { $k, $v = $_.Split('=', 2); [pscustomobject]@{ Name = $k.Trim(); Value = $v.Trim() } })
$groups = @('자사·계열사','경쟁·관련사','정부·정책','축산·식품 업황','증시·거시', $RefGroup)
$icons = @{ '자사·계열사'='🏢'; '경쟁·관련사'='🔍'; '정부·정책'='🏛️'; '축산·식품 업황'='🐄'; '증시·거시'='📈'; $RefGroup='📌' }
function Get-CountText($d) { if ($d.Count -ge 2) { " · **$($d.Count)개 매체**" } else { '' } }
function Get-TagText($d) { if ($d.Tag) { "``[$($d.Tag)]`` " } else { '' } }

# ---------- Markdown ----------
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("# 📰 뉴스 클리핑 — $Title")
[void]$sb.AppendLine("> 기간: $Period · 수록 $($main.Count)건 · 출처: $Source")
if ($summaryLines.Count -gt 0) {
  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("## ✅ 오늘의 3줄 요약")
  $n = 1; foreach ($s in $summaryLines) { [void]$sb.AppendLine("$n. $s"); $n++ }
}
if ($cmp.Count -gt 0 -or $marketItems.Count -gt 0) {
  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("## 📊 시장 지표·자사 주가")
  if ($cmp.Count -gt 0) {
    [void]$sb.AppendLine("| 구분 | 항목 | 기준일 | 값 | 전일 대비 | 전월 대비 | YTD | 전년 대비 |")
    [void]$sb.AppendLine("|---|---|---|---|---|---|---|---|")
    foreach ($c in $cmp) { [void]$sb.AppendLine("| $($c.G) | $($c.N) | $($c.D) | $($c.V) | $(PctTxt $c.PR) | $(PctTxt $c.MR) | $(PctTxt $c.SR) | $(PctTxt $c.YR) |") }
  }
  if ($marketItems.Count -gt 0) {
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("기사 기준 지표 (비교 데이터 없음): " + (($marketItems | ForEach-Object { "$($_.Name) $($_.Value)" }) -join ' · '))
  }
}
$alerts = @($main | Where-Object { $_.Alert })
if ($alerts.Count -gt 0) {
  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("## 🚨 가축질병 경보")
  foreach ($d in $alerts) { [void]$sb.AppendLine("- **$($d.Title)** — $($d.Sum) [$($d.Press)]($($d.Url)) · $($d.Time)") }
}
[void]$sb.AppendLine("")
[void]$sb.AppendLine("> $Note")
foreach ($g in $groups) {
  $items = @($data | Where-Object { $_.Group -eq $g })
  if ($items.Count -eq 0) { continue }
  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("## $($icons[$g]) $g")
  if ($g -eq $RefGroup) { [void]$sb.AppendLine("_기간 밖에 나왔지만 지난 클리핑에 없던 자사 기사입니다._") }
  foreach ($d in $items) {
    $mark = $(if ($d.Alert) { '🚨 ' } else { '' })
    [void]$sb.AppendLine("- $mark$(Get-TagText $d)**$($d.Title)** — $($d.Sum) [$($d.Press)]($($d.Url)) · $($d.Time)$(Get-CountText $d) · ``$($d.Kw)``")
  }
}
[void]$sb.AppendLine("")
[void]$sb.AppendLine("## 기간 내 기사가 없는 키워드")
[void]$sb.AppendLine($NoNews)
[System.IO.File]::WriteAllText($Md, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

# ---------- Excel ----------
$NC = 11   # 열 수
$xl = New-Object -ComObject Excel.Application
$xl.Visible = $false
$xl.DisplayAlerts = $false
try {
  $wb = $xl.Workbooks.Add()
  while ($wb.Worksheets.Count -gt 1) { $wb.Worksheets.Item($wb.Worksheets.Count).Delete() }
  $ws = $wb.Worksheets.Item(1)
  $ws.Name = '클리핑'
  $ws.Cells.Item(1,1).Value2 = "뉴스 클리핑 — $Title"
  $ws.Cells.Item(1,1).Font.Bold = $true
  $ws.Cells.Item(1,1).Font.Size = 14
  $ws.Cells.Item(2,1).Value2 = "기간: $Period · 수록 $($main.Count)건 · 가축질병 경보 $($alerts.Count)건 · 출처: $Source" + $(if ($cmp.Count -gt 0 -or $marketItems.Count -gt 0) { " · 시장 지표·자사 주가는 다음 시트" } else { "" })
  $row = 3
  if ($summaryLines.Count -gt 0) {
    $ws.Cells.Item($row,1).Value2 = '오늘의 3줄 요약'
    $ws.Cells.Item($row,1).Font.Bold = $true
    $row++
    $n = 1
    foreach ($s in $summaryLines) {
      $rg = $ws.Range($ws.Cells.Item($row,2), $ws.Cells.Item($row,$NC))
      $rg.Merge()
      $ws.Cells.Item($row,1).Value2 = [double]$n
      $ws.Cells.Item($row,2).Value2 = $s
      $rg.WrapText = $true
      $ws.Rows.Item($row).RowHeight = 30
      $ws.Range($ws.Cells.Item($row,1), $ws.Cells.Item($row,$NC)).Interior.Color = 0xE2F0D9
      $row++; $n++
    }
  }

  $hdrRow = $row + 1
  $cols = @('No','구분','경보','성격','키워드','제목','요약','매체','보도건수','게재(KST)','링크')
  for ($c = 0; $c -lt $cols.Count; $c++) { $ws.Cells.Item($hdrRow, $c+1).Value2 = $cols[$c] }
  $r = $hdrRow + 1
  $i = 1
  foreach ($g in $groups) {
    foreach ($d in @($data | Where-Object { $_.Group -eq $g })) {
      $ws.Cells.Item($r,1).Value2 = [double]$i
      $vals = @($d.Group, $(if ($d.Alert) { '🚨 질병' } else { '' }), $d.Tag, $d.Kw, $d.Title, $d.Sum, $d.Press)
      for ($c = 0; $c -lt $vals.Count; $c++) { $ws.Cells.Item($r,$c+2).NumberFormat = '@'; $ws.Cells.Item($r,$c+2).Value2 = [string]$vals[$c] }
      if ($d.Count -ge 1) { $ws.Cells.Item($r,9).Value2 = [double]$d.Count }
      $ws.Cells.Item($r,10).NumberFormat = '@'
      $ws.Cells.Item($r,10).Value2 = $d.Time
      [void]$ws.Hyperlinks.Add($ws.Cells.Item($r,11), $d.Url, '', $d.Url, '기사 보기')
      $r++; $i++
    }
  }
  $last = $r - 1
  $all = $ws.Range($ws.Cells.Item($hdrRow,1), $ws.Cells.Item($last,$NC))
  $all.WrapText = $true
  $all.VerticalAlignment = -4160
  $all.Borders.LineStyle = 1
  $all.Borders.Color = 0xBFBFBF
  $h = $ws.Range($ws.Cells.Item($hdrRow,1), $ws.Cells.Item($hdrRow,$NC))
  $h.Font.Bold = $true
  $h.Interior.Color = 0xD9D9D9
  $h.HorizontalAlignment = -4108
  $widths = @(5, 13, 8, 11, 16, 42, 55, 13, 9, 13, 10)
  for ($c = 0; $c -lt $widths.Count; $c++) { $ws.Columns.Item($c+1).ColumnWidth = $widths[$c] }
  $fill = @{ '자사·계열사'=0xD9E9FD; '경쟁·관련사'=0xFBF1EA; '정부·정책'=0xDAEFE2; '축산·식품 업황'=0xCCF2FF; '증시·거시'=0xF2F2F2; $RefGroup=0xE6E6E6 }
  for ($rr = $hdrRow+1; $rr -le $last; $rr++) {
    $g = $ws.Cells.Item($rr,2).Text
    $line = $ws.Range($ws.Cells.Item($rr,1), $ws.Cells.Item($rr,$NC))
    if ($fill.ContainsKey($g)) { $line.Interior.Color = $fill[$g] }
    if ($g -eq $RefGroup) { $ws.Range($ws.Cells.Item($rr,1), $ws.Cells.Item($rr,10)).Font.Italic = $true }
    if ($ws.Cells.Item($rr,3).Text -ne '') {
      $ws.Range($ws.Cells.Item($rr,1), $ws.Cells.Item($rr,10)).Font.Color = 0x0000C0   # 빨간 글씨 (BGR)
      $ws.Range($ws.Cells.Item($rr,1), $ws.Cells.Item($rr,10)).Font.Bold = $true
    }
  }
  $ws.UsedRange.Font.Name = '맑은 고딕'
  $ws.Range($ws.Cells.Item($hdrRow,1), $ws.Cells.Item($last,$NC)).Font.Size = 10
  [void]$all.AutoFilter()
  $ws.Activate()
  $xl.ActiveWindow.SplitRow = $hdrRow
  $xl.ActiveWindow.SplitColumn = 0
  $xl.ActiveWindow.FreezePanes = $true

  # ----- 시장 지표·자사 주가 시트 (기사 시트와 분리: 전일·전월·YTD·전년 비교 + 그래프) -----
  if ($cmp.Count -gt 0 -or $marketItems.Count -gt 0) {
    $wsm = $wb.Worksheets.Add([Type]::Missing, $ws)
    $wsm.Name = '시장 지표·자사 주가'
    $wsm.Cells.Item(1,1).Value2 = "시장 지표·자사 주가 — $Title"
    $wsm.Cells.Item(1,1).Font.Bold = $true
    $wsm.Cells.Item(1,1).Font.Size = 14
    $wsm.Cells.Item(2,1).Value2 = 'Daum 금융 종가 기준. 전월·전년은 한 달 전·1년 전 같은 날짜(장이 없으면 직전 거래일), YTD는 작년 마지막 거래일 대비. 환율은 매매기준율.'
    $hdrM = 4
    $mc = @('구분','항목','기준일','값','전일','전일 대비','전월','전월 대비','연초(작년 말)','YTD','전년','전년 대비')
    for ($c = 0; $c -lt $mc.Count; $c++) { $wsm.Cells.Item($hdrM, $c+1).Value2 = $mc[$c] }
    $rm = $hdrM + 1
    foreach ($c in $cmp) {
      $txt = @{ 1 = $c.G; 2 = $c.N; 3 = $c.D; 4 = $c.V; 5 = $c.P; 7 = $c.M; 9 = $c.S; 11 = $c.Y }
      foreach ($k in $txt.Keys) { $wsm.Cells.Item($rm,$k).NumberFormat = '@'; $wsm.Cells.Item($rm,$k).Value2 = [string]$txt[$k] }
      $num = @{ 6 = $c.PR; 8 = $c.MR; 10 = $c.SR; 12 = $c.YR }
      foreach ($k in $num.Keys) {
        if ($num[$k] -ne '') {
          $v = [double]::Parse($num[$k], [cultureinfo]::InvariantCulture) / 100
          $wsm.Cells.Item($rm,$k).NumberFormat = '+0.00%;-0.00%;0.00%'
          $wsm.Cells.Item($rm,$k).Value2 = [double]$v
          if ($v -lt 0) { $wsm.Cells.Item($rm,$k).Font.Color = 0xC00000 } elseif ($v -gt 0) { $wsm.Cells.Item($rm,$k).Font.Color = 0x0000C0 }
        }
      }
      if ($c.G -eq '자사 주가') { $wsm.Range($wsm.Cells.Item($rm,1), $wsm.Cells.Item($rm,12)).Interior.Color = 0xD9E9FD }
      $rm++
    }
    $lastM = $rm - 1
    if ($cmp.Count -gt 0) {
      $mr = $wsm.Range($wsm.Cells.Item($hdrM,1), $wsm.Cells.Item($lastM,12))
      $mr.Borders.LineStyle = 1; $mr.Borders.Color = 0xBFBFBF
      $hm = $wsm.Range($wsm.Cells.Item($hdrM,1), $wsm.Cells.Item($hdrM,12)); $hm.Font.Bold = $true; $hm.Interior.Color = 0xD9D9D9; $hm.HorizontalAlignment = -4108
    }
    if ($marketItems.Count -gt 0) {
      $rm++
      $wsm.Cells.Item($rm,1).Value2 = '기사 기준 지표 (비교 데이터 없음)'
      $wsm.Cells.Item($rm,1).Font.Bold = $true
      $rm++
      foreach ($m in $marketItems) { $wsm.Cells.Item($rm,2).Value2 = $m.Name; $wsm.Cells.Item($rm,4).NumberFormat = '@'; $wsm.Cells.Item($rm,4).Value2 = $m.Value; $rm++ }
    }
    $w = @(10, 24, 11, 12, 12, 9, 18, 9, 18, 9, 20, 9)
    for ($k = 0; $k -lt $w.Count; $k++) { $wsm.Columns.Item($k+1).ColumnWidth = $w[$k] }
    $wsm.UsedRange.Font.Name = '맑은 고딕'
    $wsm.Range($wsm.Cells.Item($hdrM,1), $wsm.Cells.Item([Math]::Max($rm,$hdrM),12)).Font.Size = 10

    # --- 그래프 1: 등락률 비교 (전월·YTD·전년) 막대 ---
    $chartTop = $wsm.Cells.Item($rm + 2, 1).Top
    if ($cmp.Count -gt 0) {
      $co = $wsm.ChartObjects().Add($wsm.Cells.Item(1,1).Left, $chartTop, 760, 420)
      $ch = $co.Chart
      $ch.ChartType = 57   # 가로 묶은 막대
      while ($ch.SeriesCollection().Count -gt 0) { $ch.SeriesCollection(1).Delete() }
      $cats = $wsm.Range($wsm.Cells.Item($hdrM+1,2), $wsm.Cells.Item($lastM,2))
      foreach ($pair in @(@(8,'전월 대비'), @(10,'YTD'), @(12,'전년 대비'))) {
        $sr = $ch.SeriesCollection().NewSeries()
        $sr.Name = $pair[1]
        $sr.Values = $wsm.Range($wsm.Cells.Item($hdrM+1,$pair[0]), $wsm.Cells.Item($lastM,$pair[0]))
        $sr.XValues = $cats
      }
      $ch.HasTitle = $true; $ch.ChartTitle.Text = '등락률 비교 (전월 · YTD · 전년 대비)'
      $ch.Axes(1).ReversePlotOrder = $true   # 표와 같은 순서로 위에서부터
      $ch.Axes(1).TickLabelPosition = -4134  # 항목 이름을 막대와 겹치지 않게 왼쪽 끝에
      $ch.Axes(2).TickLabels.NumberFormat = '0%'
      $ch.HasLegend = $true; $ch.Legend.Position = -4107
      $chartTop = $chartTop + 440
    }

    # --- 그래프 2·3: 올해 추이 (올해 첫 거래일 = 100) ---
    if ($MarketHist -and (Test-Path -LiteralPath $MarketHist)) {
      $hl = @(Get-Content -LiteralPath $MarketHist -Encoding UTF8 | Where-Object { $_.Trim() })
      $hdr = $hl[0].Split("`t")
      $wsh = $wb.Worksheets.Add([Type]::Missing, $wb.Worksheets.Item($wb.Worksheets.Count))
      $wsh.Name = '추이 데이터'
      $wsh.Cells.Item(1,1).Value2 = '날짜'
      for ($k = 1; $k -lt $hdr.Count; $k++) { $wsh.Cells.Item(1,$k+1).Value2 = $hdr[$k].Split('|')[1] }
      $first = $hl[1].Split("`t")
      $wsh.Range($wsh.Cells.Item(2,1), $wsh.Cells.Item($hl.Count,1)).NumberFormat = '@'
      for ($r = 1; $r -lt $hl.Count; $r++) {
        $c = $hl[$r].Split("`t")
        $wsh.Cells.Item($r+1, 1).Value2 = [string]$c[0]
        for ($k = 1; $k -lt $c.Count; $k++) {
          if ($c[$k] -ne '' -and $first[$k] -ne '') { $wsh.Cells.Item($r+1, $k+1).Value2 = [double]([math]::Round([double]::Parse($c[$k], [cultureinfo]::InvariantCulture) / [double]::Parse($first[$k], [cultureinfo]::InvariantCulture) * 100, 2)) }
        }
      }
      $wsh.Rows.Item(1).Font.Bold = $true
      $wsh.Columns.Item(1).ColumnWidth = 12
      $wsh.Cells.Item(1, $hdr.Count + 2).Value2 = '올해 첫 거래일 종가를 100으로 놓은 값 (Daum 금융)'
      $wsh.UsedRange.Font.Name = '맑은 고딕'
      $nRows = $hl.Count
      $groupsChart = @(
        @{ T = '주요 지수 올해 추이 (첫 거래일 = 100)'; Grp = '시장 지표'; Skip = '원/' }
        @{ T = '자사 주가 올해 추이 (첫 거래일 = 100)'; Grp = '자사 주가'; Skip = '' }
      )
      foreach ($gc in $groupsChart) {
        if (-not (@($hdr | Select-Object -Skip 1 | Where-Object { $_.Split('|')[0] -eq $gc.Grp }).Count)) { continue }
        $co = $wsm.ChartObjects().Add($wsm.Cells.Item(1,1).Left, $chartTop, 760, 360)
        $ch = $co.Chart
        $ch.ChartType = 4   # 꺾은선
        while ($ch.SeriesCollection().Count -gt 0) { $ch.SeriesCollection(1).Delete() }
        for ($k = 1; $k -lt $hdr.Count; $k++) {
          $grp = $hdr[$k].Split('|')[0]; $nm = $hdr[$k].Split('|')[1]
          if ($grp -ne $gc.Grp -or ($gc.Skip -and $nm.StartsWith($gc.Skip))) { continue }
          $sr = $ch.SeriesCollection().NewSeries()
          $sr.Name = $nm
          $sr.Values = $wsh.Range($wsh.Cells.Item(2,$k+1), $wsh.Cells.Item($nRows,$k+1))
          $sr.XValues = $wsh.Range($wsh.Cells.Item(2,1), $wsh.Cells.Item($nRows,1))
        }
        $ch.HasTitle = $true; $ch.ChartTitle.Text = $gc.T
        $ch.HasLegend = $true; $ch.Legend.Position = -4107
        $ch.Axes(1).TickLabelSpacing = 21
        $chartTop = $chartTop + 380
      }
    }
    $wsm.Activate(); $xl.ActiveWindow.SplitRow = $hdrM; $xl.ActiveWindow.FreezePanes = $true
  }

  $ws2 = $wb.Worksheets.Add([Type]::Missing, $wb.Worksheets.Item($wb.Worksheets.Count))
  $ws2.Name = '키워드 현황'
  $ws2.Cells.Item(1,1).Value2 = '구분'
  $ws2.Cells.Item(1,2).Value2 = '키워드'
  $ws2.Cells.Item(1,3).Value2 = '수록 기사 수'
  $kwRow = 2
  $first = $hdrRow + 1
  foreach ($g in $groups) {
    $kws = @($data | Where-Object { $_.Group -eq $g } | ForEach-Object { $_.Kw.Split(',') | ForEach-Object { $_.Trim() } } | Sort-Object -Unique)
    foreach ($k in $kws) {
      $ws2.Cells.Item($kwRow,1).Value2 = $g
      $ws2.Cells.Item($kwRow,2).Value2 = $k
      $ws2.Cells.Item($kwRow,3).Formula = "=COUNTIFS(클리핑!`$E`$$($first):`$E`$$last,""*""&B$kwRow&""*"",클리핑!`$B`$$($first):`$B`$$last,A$kwRow)"
      $kwRow++
    }
  }
  $ws2.Cells.Item($kwRow+1,1).Value2 = '가축질병 경보'
  $ws2.Cells.Item($kwRow+1,3).Formula = "=COUNTIF(클리핑!`$C`$$($first):`$C`$$last,""?*"")"
  $ws2.Cells.Item($kwRow+2,1).Value2 = '기간 내 기사 없음'
  $ws2.Cells.Item($kwRow+2,2).Value2 = $NoNews
  $ws2.Cells.Item($kwRow+3,1).Value2 = '참고'
  $ws2.Cells.Item($kwRow+3,2).Value2 = $Note
  $ws2.Range("A1:C1").Font.Bold = $true
  $ws2.Range("A1:C1").Interior.Color = 0xD9D9D9
  $ws2.Columns.Item(1).ColumnWidth = 18
  $ws2.Columns.Item(2).ColumnWidth = 60
  $ws2.Columns.Item(3).ColumnWidth = 12
  $ws2.Range("B$($kwRow+2):B$($kwRow+3)").WrapText = $true
  $ws2.UsedRange.Font.Name = '맑은 고딕'
  $ws2.UsedRange.Font.Size = 10
  try { $th = $wb.Worksheets.Item('추이 데이터'); $th.Move([Type]::Missing, $wb.Worksheets.Item($wb.Worksheets.Count)) } catch { }
  $xl.Calculate()
  $ws.Activate()
  if (Test-Path -LiteralPath $Xlsx) { Remove-Item -LiteralPath $Xlsx -Force }
  $wb.SaveAs($Xlsx, 51)
  $wb.Close($false)
  "OK rows=$($main.Count) ref=$($data.Count - $main.Count) alerts=$($alerts.Count) summary=$($summaryLines.Count) market=$($cmp.Count)+$($marketItems.Count)"
} finally {
  $xl.Quit()
  [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($xl)
}
