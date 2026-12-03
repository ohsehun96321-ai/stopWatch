# market_compare.ps1 — 시장 지표·자사 주가를 기준일 값과 전일·전월·YTD·전년 대비로 비교해 TSV로 저장 (Daum 금융)
# 사용: & market_compare.ps1 -Date "2026-12-02" -Out "<임시>\market.tsv" -HistOut "<임시>\market_hist.tsv"
#   -Date   : 기간 마지막 거래일 (예: 기간이 12/2 08:00~12/3 08:00이면 12/2). 장이 없으면 그 이전 마지막 거래일.
#   전월·전년: 한 달 전·1년 전 같은 날짜(장이 없으면 직전 거래일)와 비교. YTD: 작년 마지막 거래일 종가와 비교.
#   -HistOut: (선택) 올해 첫 거래일부터 기준일까지 일별 종가 (그래프용). 열: 날짜 + 항목별 종가
# 출력 TSV 열: 구분 항목 기준일 기준값 전일 전일대비% 전월(날짜) 전월대비% 전년(날짜) 전년대비% 연초(날짜) YTD%
#   (대비% 열은 숫자, 예: 1.22 / -8.71)
param([string]$Date, [string]$Out, [string]$HistOut = '')

$h = @{ 'Referer' = 'https://finance.daum.net/'; 'User-Agent' = 'Mozilla/5.0'; 'Accept' = 'application/json' }
$base = [datetime]::ParseExact($Date, 'yyyy-MM-dd', $null)
$series = @(
  @{ G = '시장 지표'; N = '코스피';                 U = 'https://finance.daum.net/api/market_index/days?market=KOSPI&pagination=true' }
  @{ G = '시장 지표'; N = '코스닥';                 U = 'https://finance.daum.net/api/market_index/days?market=KOSDAQ&pagination=true' }
  @{ G = '시장 지표'; N = '원/달러 (매매기준율)';      U = 'https://finance.daum.net/api/exchanges/FRX.KRWUSD/days?symbolCode=FRX.KRWUSD&pagination=true' }
  @{ G = '시장 지표'; N = '원/엔 (100엔, 매매기준율)'; U = 'https://finance.daum.net/api/exchanges/FRX.KRWJPY/days?symbolCode=FRX.KRWJPY&pagination=true' }
  @{ G = '시장 지표'; N = '다우존스 (미국)';          U = 'https://finance.daum.net/api/quote/US.DJI/days?symbolCode=US.DJI&pagination=true' }
  @{ G = '시장 지표'; N = '나스닥 (미국)';            U = 'https://finance.daum.net/api/quote/US.COMP/days?symbolCode=US.COMP&pagination=true' }
)
$stocks = [ordered]@{ '이지홀딩스' = 'A035810'; '마니커' = 'A027740'; '마니커에프앤지' = 'A195500'; '팜스토리' = 'A027710'; '우리손에프앤지' = 'A073560'; '옵티팜' = 'A153710'; '정다운' = 'A208140' }
foreach ($n in $stocks.Keys) { $c = $stocks[$n]; $series += @{ G = '자사 주가'; N = $n; U = "https://finance.daum.net/api/quote/$c/days?symbolCode=$c&pagination=true"; Won = $true } }

function Get-History($url, $until) {
  $rows = New-Object System.Collections.Generic.List[object]
  for ($p = 1; $p -le 10; $p++) {
    $r = Invoke-RestMethod -Uri "$url&page=$p&perPage=100" -Headers $h -TimeoutSec 20
    if (-not $r.data) { break }
    foreach ($d in $r.data) {
      $v = $(if ($null -ne $d.tradePrice) { [double]$d.tradePrice } else { [double]$d.basePrice })
      $rows.Add([pscustomobject]@{ D = ([datetime]$d.date).Date; V = $v })
    }
    if ($rows[$rows.Count - 1].D -lt $until) { break }
  }
  $rows
}
function At($hist, $day) { $hist | Where-Object { $_.D -le $day } | Sort-Object D -Descending | Select-Object -First 1 }
function Pct($a, $b) { if (-not $b -or $b.V -eq 0) { return '' }; [math]::Round(($a.V - $b.V) / $b.V * 100, 2).ToString([cultureinfo]::InvariantCulture) }
function Fmt($v, $won) { if ($won) { '{0:N0}원' -f $v } else { '{0:N2}' -f $v } }
function RefTxt($x, $won, $fmt) { if ($x) { "$(Fmt $x.V $won) ($($x.D.ToString($fmt, [cultureinfo]::InvariantCulture)))" } else { '' } }

$lines = New-Object System.Collections.Generic.List[string]
$histAll = [ordered]@{}
foreach ($s in $series) {
  try {
    $hist = Get-History $s.U $base.AddYears(-1).AddDays(-10)
    $cur = At $hist $base
    if (-not $cur) { continue }
    $prev = $hist | Where-Object { $_.D -lt $cur.D } | Sort-Object D -Descending | Select-Object -First 1
    $mon = At $hist $cur.D.AddMonths(-1)
    $yr = At $hist $cur.D.AddYears(-1)
    $ytd = At $hist (Get-Date -Year $cur.D.Year -Month 1 -Day 1).Date.AddDays(-1)
    $lines.Add((@(
      $s.G, $s.N, $cur.D.ToString('yyyy-MM-dd'), (Fmt $cur.V $s.Won),
      $(if ($prev) { Fmt $prev.V $s.Won } else { '' }), (Pct $cur $prev),
      (RefTxt $mon $s.Won 'M/d'), (Pct $cur $mon),
      (RefTxt $yr $s.Won 'yy/M/d'), (Pct $cur $yr),
      (RefTxt $ytd $s.Won 'yy/M/d'), (Pct $cur $ytd)
    ) -join "`t"))
    $histAll[$s.N] = @{ G = $s.G; H = @($hist | Where-Object { $_.D.Year -eq $cur.D.Year -and $_.D -le $cur.D } | Sort-Object D) }
  } catch { Write-Warning "$($s.N): $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"; $lines.Add("$($s.G)`t$($s.N)`t(미확인)`t`t`t`t`t`t`t`t`t") }
}
[System.IO.File]::WriteAllText($Out, ($lines -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
"market rows: $($lines.Count) → $Out"

if ($HistOut) {
  # 날짜 축: 코스피 거래일 기준. 각 항목은 그 날짜 이전 마지막 값으로 채운다 (해외 지수·환율 휴일 보정)
  $dates = @($histAll['코스피'].H | ForEach-Object { $_.D })
  $names = @($histAll.Keys)
  $out2 = New-Object System.Collections.Generic.List[string]
  $out2.Add((@('날짜') + @($names | ForEach-Object { "$($histAll[$_].G)|$_" })) -join "`t")
  foreach ($d in $dates) {
    $vals = foreach ($n in $names) { $x = $histAll[$n].H | Where-Object { $_.D -le $d } | Select-Object -Last 1; if ($x) { $x.V.ToString([cultureinfo]::InvariantCulture) } else { '' } }
    $out2.Add((@($d.ToString('yyyy-MM-dd')) + @($vals)) -join "`t")
  }
  [System.IO.File]::WriteAllText($HistOut, ($out2 -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
  "history rows: $($dates.Count) → $HistOut"
}
