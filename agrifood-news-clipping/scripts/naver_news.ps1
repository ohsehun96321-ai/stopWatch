# naver_news.ps1 — 네이버 뉴스 검색 API(NAVER API HUB)로 기간 내 기사를 모아 TSV로 저장
# 준비: 네이버 클라우드 플랫폼 콘솔 → NAVER API HUB → 서비스 이용 신청 → Application 등록(API: 뉴스) → 인증 정보의
#       Client ID / Client Secret 을 사용자 환경 변수 NAVER_CLIENT_ID / NAVER_CLIENT_SECRET 에 직접 저장한다 (스크립트·대화에 키를 적지 않는다).
#       (2026-07-31부터 developers.naver.com 에서는 검색 API 신규 발급이 막혔고, 옛 키는 API HUB에서 쓸 수 없다)
# 사용: & naver_news.ps1 -Keywords "이지홀딩스,하림,..." -Own "이지홀딩스,..." -Start "2026-12-02 08:00" -End "2026-12-03 08:00" -Out "<경로>\naver.tsv"
# 출력 TSV 열: portal 키워드 게재(KST) 매체 제목 요약 링크   (collect.js의 clipReport 출력과 같은 순서)
param([string]$Keywords, [string]$Own = '', [string]$Start, [string]$End, [string]$Out, [int]$MaxStart = 1000)

$id = [Environment]::GetEnvironmentVariable('NAVER_CLIENT_ID', 'User')
$secret = [Environment]::GetEnvironmentVariable('NAVER_CLIENT_SECRET', 'User')
if (-not $id) { $id = $env:NAVER_CLIENT_ID }
if (-not $secret) { $secret = $env:NAVER_CLIENT_SECRET }
if (-not $id -or -not $secret) { throw '네이버 API 키가 없습니다. 환경 변수 NAVER_CLIENT_ID / NAVER_CLIENT_SECRET 를 설정하세요.' }
$headers = @{ 'X-NCP-APIGW-API-KEY-ID' = $id; 'X-NCP-APIGW-API-KEY' = $secret }

$kst = [TimeZoneInfo]::FindSystemTimeZoneById('Korea Standard Time')
$startT = [datetime]::ParseExact($Start, 'yyyy-MM-dd HH:mm', $null)
$endT = [datetime]::ParseExact($End, 'yyyy-MM-dd HH:mm', $null)
$ownSet = @{}; foreach ($o in $Own.Split(',')) { if ($o.Trim()) { $ownSet[$o.Trim()] = $true } }
$noise = @{
  '정다운' = '정다운\s*기자|정다운\s*[가-힣]{0,2}기자'
  '사조'   = '문예사조|사조직|서예 사조|사조의 흐름'
  '치킨'   = '치킨게임|치킨으로|치킨 합작|\d치킨'
  '사료'   = '역사\s*사료|사료 분석해|독립운동가 사료'
  '하림'   = '하림\s*스님|\(하림\)|[가-힣]하림\s*(대표|씨|작가)'
}
Add-Type -AssemblyName System.Web
function Clean($s) { [System.Web.HttpUtility]::HtmlDecode(($s -replace '<[^>]+>', '')).Trim() }
function Norm($s) { ($s -replace '\s', '').ToLower() }
function Get-Press($url) { try { ([uri]$url).Host -replace '^(www|m|news|n\.news)\.', '' } catch { '' } }

$seen = @{}
$rows = New-Object System.Collections.Generic.List[string]
$counts = [ordered]@{}
foreach ($kw in ($Keywords.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
  $n = 0
  for ($s = 1; $s -le $MaxStart; $s += 100) {
    $u = "https://naverapihub.apigw.ntruss.com/search/v1/news?query=$([uri]::EscapeDataString($kw))&display=100&start=$s&sort=date&format=json"
    try { $r = Invoke-RestMethod -Uri $u -Headers $headers -TimeoutSec 20 } catch { $counts[$kw] = "ERR $($_.Exception.Message)"; break }
    if (-not $r.items -or $r.items.Count -eq 0) { break }
    $older = $false
    foreach ($it in $r.items) {
      $t = [TimeZoneInfo]::ConvertTime([datetimeoffset]::Parse($it.pubDate), $kst).DateTime
      if ($t -lt $startT) { $older = $true; continue }
      if ($t -ge $endT) { continue }
      $title = Clean $it.title; $desc = Clean $it.description
      $txt = "$title $desc"
      $hit = $(if ($ownSet.ContainsKey($kw)) { (Norm $txt).Contains((Norm $kw)) } else { (Norm $title).Contains((Norm $kw)) })
      if (-not $hit) { continue }
      if ($noise.ContainsKey($kw) -and ($txt -match $noise[$kw])) { continue }
      if ($kw -eq '정다운' -and ($txt -notmatch '오리|㈜정다운|정다운\(')) { continue }
      $link = $(if ($it.originallink) { $it.originallink } else { $it.link })
      if ($seen.ContainsKey($link)) { continue }
      $seen[$link] = $true
      $rows.Add((@('naver', $kw, $t.ToString('yyyy-MM-dd HH:mm'), (Get-Press $link), $title, ($desc.Substring(0, [Math]::Min(120, $desc.Length))), $it.link) -join "`t"))
      $n++
    }
    if ($older) { break }
  }
  if (-not $counts.Contains($kw)) { $counts[$kw] = $n }
}
[System.IO.File]::WriteAllText($Out, ($rows -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
"naver: $($rows.Count)건 저장 → $Out"
($counts.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '
