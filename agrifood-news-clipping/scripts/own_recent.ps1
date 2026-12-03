# own_recent.ps1 — '참고(기간 밖 자사)' 칸용: 자사·계열사 키워드를 Daum에서 최근 7일 범위로 검색해
#                  이번 기간 이전에 나왔고 지난 클리핑(md)에 없는 기사만 TSV로 저장한다.
# 사용: & own_recent.ps1 -Own "이지홀딩스,이지바이오,..." -From "2026-11-26 08:00" -To "2026-12-02 08:00" -ClipDir "<clippings 폴더>" -Out "<임시>\own.tsv"
#   -From/-To: 참고 칸 범위 (보통 이번 기간 시작 7일 전 ~ 이번 기간 시작)
# 출력 TSV 열: 키워드 게재 매체 제목 요약 링크
# 제외 기준: (1) clippings\seen_urls.txt 에 있는 링크 (지난 클리핑에서 같은 사건으로 묶인 모든 기사), (2) 지난 클리핑 제목과 유사도 0.45 이상
param([string]$Own, [string]$From, [string]$To, [string]$ClipDir, [string]$Out, [int]$MaxPages = 5)

Add-Type -AssemblyName System.Web
$h = @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36' }
$fromT = [datetime]::ParseExact($From, 'yyyy-MM-dd HH:mm', $null)
$toT = [datetime]::ParseExact($To, 'yyyy-MM-dd HH:mm', $null)
$sd = $fromT.ToString('yyyyMMddHHmmss'); $ed = $toT.ToString('yyyyMMddHHmmss')
function Txt($s, $sep = '') { [System.Web.HttpUtility]::HtmlDecode(($s -replace '<[^>]+>', $sep -replace '\s+', ' ')).Trim() }
function Norm($s) { ($s -replace '[^가-힣a-zA-Z0-9]', '').ToLower() }

# 글자 2개 묶음(바이그램) 유사도: 제목이 달라도 같은 사건이면 0.45 이상이 나온다
function Bigrams($s) { $s = Norm $s; $g = New-Object 'System.Collections.Generic.HashSet[string]'; for ($i = 0; $i -lt $s.Length - 1; $i++) { [void]$g.Add($s.Substring($i, 2)) }; ,$g }
function Sim($a, $b) { if ($a.Count -eq 0 -or $b.Count -eq 0) { return 0 }; $n = 0; foreach ($x in $a) { if ($b.Contains($x)) { $n++ } }; $n / ($a.Count + $b.Count - $n) }

# 지난 클리핑에 실린 기사 (제목 + 요약을 함께 비교해 같은 사건의 다른 매체 기사도 걸러낸다)
$past = New-Object System.Collections.Generic.List[object]
if ($ClipDir -and (Test-Path $ClipDir)) {
  Get-ChildItem $ClipDir -Filter '*_뉴스클리핑.md' | Where-Object { $_.Name -notmatch '_test' } | ForEach-Object {
    foreach ($m in [regex]::Matches((Get-Content $_.FullName -Raw -Encoding UTF8), '\*\*(.+?)\*\* — ([^\[]*)')) {
      $past.Add([pscustomobject]@{ T = (Bigrams $m.Groups[1].Value); S = (Bigrams ($m.Groups[1].Value + ' ' + $m.Groups[2].Value)) })
    }
  }
}
# 지난 클리핑에서 같은 사건으로 묶여 처리된 모든 기사 링크 (clippings\seen_urls.txt, 한 줄에 하나)
$seenUrls = @{}
if ($ClipDir -and (Test-Path (Join-Path $ClipDir 'seen_urls.txt'))) { Get-Content (Join-Path $ClipDir 'seen_urls.txt') -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $seenUrls[$_.Trim()] = $true } }

$seen = @{}
$rows = New-Object System.Collections.Generic.List[string]
foreach ($kw in ($Own.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
  for ($p = 1; $p -le $MaxPages; $p++) {
    $u = "https://search.daum.net/search?w=news&sort=recency&period=u&sd=$sd&ed=$ed&q=$([uri]::EscapeDataString($kw))&p=$p"
    try { $html = (Invoke-WebRequest -Uri $u -Headers $h -UseBasicParsing -TimeoutSec 20).Content } catch { break }
    $lis = [regex]::Matches($html, '<li[^>]*>.*?</li>', 'Singleline') | Where-Object { $_.Value -match 'v\.daum\.net/v/|cp\.news\.search\.daum\.net/p/\d' }
    if (-not $lis) { break }
    foreach ($li in $lis) {
      $links = [regex]::Matches($li.Value, '<a[^>]+href="(https?://(?:v\.daum\.net/v/\d+|cp\.news\.search\.daum\.net/p/\d+))"[^>]*>(.*?)</a>', 'Singleline') | Where-Object { (Txt $_.Groups[2].Value).Length -gt 5 }
      if (-not $links) { continue }
      $url = $links[0].Groups[1].Value; $title = Txt $links[0].Groups[2].Value
      $snip = $(if ($links.Count -gt 1) { Txt $links[1].Groups[2].Value } else { '' })
      $all = Txt $li.Value ' '
      if (-not (Norm "$title $snip").Contains((Norm $kw))) { continue }
      if ($kw -eq '정다운' -and ("$title $snip" -notmatch '오리|㈜정다운|정다운\(')) { continue }
      $time = ''
      $vm = [regex]::Match($url, 'v\.daum\.net/v/(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})')
      if ($vm.Success) { $time = "$($vm.Groups[1].Value)-$($vm.Groups[2].Value)-$($vm.Groups[3].Value) $($vm.Groups[4].Value):$($vm.Groups[5].Value)" }
      else { $dm = [regex]::Match($all, '(\d{4})\.(\d{2})\.(\d{2})'); if ($dm.Success) { $time = "$($dm.Groups[1].Value)-$($dm.Groups[2].Value)-$($dm.Groups[3].Value)" } }
      if (-not $time) { continue }
      $tt = [datetime]::Parse($time)
      if ($tt -lt $fromT.Date -or $tt -ge $toT) { continue }
      if ($seen.ContainsKey($url)) { continue }
      $tg = Bigrams $title
      $dup = $false
      if ($seenUrls.ContainsKey($url)) { $dup = $true }
      foreach ($pp in $past) { if ($dup) { break }; if ((Sim $tg $pp.T) -ge 0.45) { $dup = $true } }
      if ($dup) { continue }
      $seen[$url] = $true
      $press = ($all -split ' ')[0]
      $rows.Add((@($kw, $time, $press, $title, $snip.Substring(0, [Math]::Min(150, $snip.Length)), $url) -join "`t"))
    }
  }
}
[System.IO.File]::WriteAllText($Out, ($rows -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
"own-recent: $($rows.Count)건 → $Out"
