# stock_prices.ps1 — 자사 상장사의 지정 거래일 종가·등락률을 Daum 금융에서 읽어 -Market 형식 문자열로 출력
# 사용: & stock_prices.ps1 -Date "2026-12-02"
#   -Date: 기간 마지막 거래일 (예: 기간이 12/2 08:00~12/3 08:00이면 12/2). 그날 장이 없었으면 그 이전 마지막 거래일을 쓴다.
param([string]$Date)

# ▼ 자사 상장사 이름과 Daum 금융 종목 코드(A + 6자리)를 넣는다
$codes = [ordered]@{ '「자사1」' = 'A000000'; '「자사2」' = 'A000000' }
$target = [datetime]::ParseExact($Date, 'yyyy-MM-dd', $null)
$h = @{ 'Referer' = 'https://finance.daum.net/'; 'User-Agent' = 'Mozilla/5.0'; 'Accept' = 'application/json' }
$parts = New-Object System.Collections.Generic.List[string]
foreach ($name in $codes.Keys) {
  $c = $codes[$name]
  try {
    $r = Invoke-RestMethod -Uri "https://finance.daum.net/api/quote/$c/days?symbolCode=$c&page=1&perPage=10&pagination=true" -Headers $h -TimeoutSec 15
    $d = $r.data | Where-Object { ([datetime]$_.date).Date -le $target } | Select-Object -First 1
    if (-not $d) { $parts.Add("$name=(미확인)"); continue }
    $rate = [math]::Round($d.changeRate * 100, 2)
    $sign = $(if ($rate -gt 0) { '+' } else { '' })
    $parts.Add(("{0} ({1} 종가)={2:N0}원 ({3}{4}%)" -f $name, ([datetime]$d.date).ToString('M/d', [cultureinfo]::InvariantCulture), [double]$d.tradePrice, $sign, $rate))
  } catch { $parts.Add("$name=(미확인)") }
}
$parts -join '|'
