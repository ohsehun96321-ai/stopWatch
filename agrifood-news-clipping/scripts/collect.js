// collect.js — 포털 뉴스 검색 결과 수집기 (내장 브라우저의 javascript_tool에서 실행)
// 사용법: 포털 탭을 하나 열고(아래 START URL), 이 파일 전체 뒤에 다음 한 줄을 붙여 실행한다.
//   await clipCollect({ keywords: [...], start: '2026-12-02T08:00', end: '2026-12-03T08:00' })
// 결과는 window.__clip 에 쌓이고, 반환값은 키워드별 건수 요약이다.
// 수집이 끝나면 같은 탭에서 clipReport({ ownKeywords: [...] }) 로 걸러낸 목록(TSV 줄)을 받는다.
//
// START URL (탭마다 하나씩 열어 둔다)
//   daum   : https://search.daum.net/search?w=news&q=test
//   nate   : https://news.nate.com/search?q=test
//   google : https://news.google.com/rss/search?q=test&hl=ko&gl=KR&ceid=KR:ko
//   bing   : https://www.bing.com/news/search?q=test&setlang=ko
// 네이버는 내장 브라우저에서 열리지 않는다 (Claude in Chrome 확장을 쓸 때만 가능).

(() => {
  const pad = n => String(n).padStart(2, '0');
  const fmt = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
  // 브라우저 시간대와 무관하게 "KST 벽시계"를 Date로 다룬다
  const kstNow = () => { const n = new Date(); return new Date(n.getTime() + (9 * 60 + n.getTimezoneOffset()) * 60000); };
  const toKst = utcDate => new Date(utcDate.getTime() + (9 * 60 + new Date().getTimezoneOffset()) * 60000);
  const ymd = d => `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}`;
  const dp = html => new DOMParser().parseFromString(html, 'text/html');
  const relTime = (txt, now) => {
    let m;
    if ((m = txt.match(/(\d+)\s*분\s*전/))) return { t: new Date(now - m[1] * 60000), exact: true };
    if ((m = txt.match(/(\d+)\s*시간\s*전/))) return { t: new Date(now - m[1] * 3600000), exact: false };
    if ((m = txt.match(/(\d+)\s*일\s*전/))) return { t: new Date(now - m[1] * 86400000), exact: false, dateOnly: true };
    if ((m = txt.match(/(\d{4})\.(\d{2})\.(\d{2})\.?\s*(\d{2}):(\d{2})/))) return { t: new Date(+m[1], m[2] - 1, +m[3], +m[4], +m[5]), exact: true };
    if ((m = txt.match(/(\d{4})\.(\d{2})\.(\d{2})/))) return { t: new Date(+m[1], m[2] - 1, +m[3]), exact: false, dateOnly: true };
    return null;
  };

  const portals = {
    // Daum: 최신순. 바쁜 키워드는 기간 지정 정확도순으로 보완
    daum: {
      async page(kw, p, cfg) {
        const acc = cfg.mode === 'accuracy';
        const q = acc ? `sort=accuracy&period=u&sd=${cfg.sdx}&ed=${cfg.edx}&DA=STC` : 'sort=recency';
        const d = dp(await (await fetch(`/search?w=news&${q}&q=${encodeURIComponent(kw)}&p=${p}`)).text());
        const out = [], seen = new Set(), now = kstNow();
        d.querySelectorAll('main li, ul li').forEach(li => {
          const as = [...li.querySelectorAll('a')].filter(a => /v\.daum\.net\/v\/|cp\.news\.search\.daum\.net\/p\/\d/.test(a.href) && a.textContent.trim().length > 5);
          if (!as.length || seen.has(as[0].href)) return; seen.add(as[0].href);
          const raw = li.textContent;
          let tm = relTime(raw, now);
          const vm = as[0].href.match(/v\.daum\.net\/v\/(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})/);
          if (vm) tm = { t: new Date(+vm[1], vm[2] - 1, +vm[3], +vm[4], +vm[5]), exact: true };
          out.push({ press: raw.trim().split(/\s{2,}/)[0], title: as[0].textContent.trim(), url: as[0].href,
                     snip: (as[1] ? as[1].textContent.trim() : '').slice(0, 240), tm, inRange: acc });
        });
        return out;
      }
    },
    // 네이트: 최신순(o=T) + 날짜 범위(ps=1&ps1&ps2). 게재 시각이 분 단위로 나온다
    nate: {
      async page(kw, p, cfg) {
        const url = `/search?q=${encodeURIComponent(kw)}&o=T&ps=1&ps1=${cfg.sd}&ps2=${cfg.ed}&page=${p}`;
        // 네이트는 EUC-KR 페이지라 직접 디코딩한다
        const buf = await (await fetch(url)).arrayBuffer();
        const d = dp(new TextDecoder('euc-kr').decode(buf));
        return [...d.querySelectorAll('li.items')].map(li => {
          const a = li.querySelector('a[href*="/view/"]');
          const title = (li.querySelector('h2.tit') || a).textContent.trim();
          const tEl = li.querySelector('span.time');
          const tTxt = tEl ? tEl.textContent.replace(/\s+/g, ' ').trim() : '';
          const tm = relTime(tTxt, kstNow());
          const press = tTxt.replace(/\d+\s*(분|시간|일)\s*전.*$/, '').replace(/\d{4}\.\d{2}\.\d{2}.*$/, '').trim();
          const snip = (li.querySelector('span.txt') || { textContent: '' }).textContent.trim().slice(0, 240);
          return { press, title, url: 'https:' + a.getAttribute('href').replace(/^https?:/, ''), snip, tm };
        }).filter(x => x.title);
      }
    },
    // 구글 뉴스 RSS: 한 번에 최대 100건, pubDate가 정확한 시각(GMT)
    google: {
      async page(kw, p, cfg) {
        if (p > 1) return [];
        const q = `${kw} after:${cfg.sdDash} before:${cfg.edNextDash}`;
        // 구글 페이지는 TrustedHTML 정책 때문에 DOMParser를 쓸 수 없어 정규식으로 읽는다
        const xml = await (await fetch(`/rss/search?q=${encodeURIComponent(q)}&hl=ko&gl=KR&ceid=KR:ko`)).text();
        const dec = s => s.replace(/<!\[CDATA\[|\]\]>/g, '').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim();
        const tag = (s, t) => { const m = s.match(new RegExp('<' + t + '[^>]*>([\\s\\S]*?)</' + t + '>')); return m ? dec(m[1]) : ''; };
        return (xml.match(/<item>[\s\S]*?<\/item>/g) || []).map(s => {
          const press = tag(s, 'source');
          let title = tag(s, 'title');
          if (press && title.endsWith(' - ' + press)) title = title.slice(0, -(press.length + 3));
          return { press, title, url: tag(s, 'link'), snip: '', tm: { t: toKst(new Date(tag(s, 'pubDate'))), exact: true } };
        });
      }
    },
    // 빙 뉴스: 최신순. 해외 기사가 섞이므로 한글 제목만 남긴다
    bing: {
      async page(kw, p, cfg) {
        const d = dp(await (await fetch(`/news/search?q=${encodeURIComponent(kw)}&qft=sortbydate%3d%221%22&setlang=ko&first=${(p - 1) * 10 + 1}`)).text());
        const now = kstNow();
        return [...d.querySelectorAll('.news-card')].map(c => {
          const a = c.querySelector('a.title');
          if (!a) return null;
          const ago = (c.querySelector('span[aria-label]') || { getAttribute: () => '' }).getAttribute('aria-label') || '';
          const tt = ago.match(/(\d+)\s*(분|시간|일)/);
          const tm = tt ? relTime(`${tt[1]}${tt[2]} 전`, now) : null;
          return { press: (c.getAttribute('data-author') || '').replace(/\s*on MSN$/, '') || (c.querySelector('.source a, .source') || { textContent: '' }).textContent.trim(),
                   title: a.textContent.trim(), url: a.href, snip: (c.querySelector('.snippet') || { textContent: '' }).textContent.trim().slice(0, 240), tm };
        }).filter(x => x && /[가-힣]/.test(x.title));
      }
    }
  };

  window.clipCollect = async (cfg) => {
    const host = location.hostname;
    const portal = /daum/.test(host) ? 'daum' : /nate/.test(host) ? 'nate' : /google/.test(host) ? 'google' : /bing/.test(host) ? 'bing' : null;
    if (!portal) throw new Error('지원하지 않는 포털 탭: ' + host);
    const start = new Date(cfg.start), end = new Date(cfg.end);
    const dash = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
    const c = { ...cfg, sd: ymd(start), ed: ymd(end), sdx: ymd(start) + '080000', edx: ymd(end) + '080000',
                sdDash: dash(new Date(start - 86400000)), edNextDash: dash(new Date(+end + 86400000)) };
    const maxPages = cfg.maxPages || 10;
    window.__clip = window.__clip || [];
    const counts = {};
    for (const kw of cfg.keywords) {
      let n = 0;
      for (let p = 1; p <= maxPages; p++) {
        let items;
        try { items = await portals[portal].page(kw, p, c); } catch (e) { counts[kw] = 'ERR ' + e.message; break; }
        if (!items.length) break;
        let older = false;
        for (const it of items) {
          const t = it.tm && it.tm.t;
          const inWin = it.inRange || (t && t >= start && t < end && !it.tm.dateOnly) ||
                        (it.tm && it.tm.dateOnly && t >= new Date(start.getFullYear(), start.getMonth(), start.getDate()) && t < end);
          if (t && t < start && !it.inRange) older = true;
          if (!inWin) continue;
          window.__clip.push({ portal, kw, press: it.press, title: it.title, url: it.url, snip: it.snip,
                               time: t ? fmt(t) + (it.tm.exact ? '' : (it.tm.dateOnly ? '(날짜만)' : '경')) : '(시각 미확인)' });
          n++;
        }
        if (older || portal === 'google') break;
      }
      if (counts[kw] === undefined) counts[kw] = n;
    }
    return { portal, total: window.__clip.length, counts };
  };

  // 걸러내기: 자사 키워드는 제목·요약 어디든, 나머지는 제목에 키워드가 있어야 남긴다. 잡음 규칙 적용 후 URL 중복 제거
  window.clipReport = (opt = {}) => {
    const own = new Set(opt.ownKeywords || []);
    // 잡음 규칙: { 키워드: 제외할 정규식 }. references/keywords.md의 잡음 표를 보고 채운다 (아래는 업종 단어 예시)
    const noise = opt.noise || {
      '치킨': /치킨게임|치킨으로|치킨 합작|\d치킨/, '사료': /역사\s*사료|사료 분석해|독립운동가 사료/
    };
    const norm = s => (s || '').replace(/\s/g, '').toLowerCase();
    const seen = new Map();
    for (const x of window.__clip || []) {
      const kn = norm(x.kw), txt = x.title + ' ' + x.snip;
      const hit = own.has(x.kw) ? norm(txt).includes(kn) : norm(x.title).includes(kn);
      if (!hit) continue;
      if (noise[x.kw] && noise[x.kw].test(txt)) continue;
      if (opt.mustHave && opt.mustHave[x.kw] && !opt.mustHave[x.kw].test(txt)) continue;   // 회사명이 흔한 이름일 때: 함께 있어야 하는 단어
      const key = x.url;
      if (seen.has(key)) { seen.get(key).kws.add(x.kw); continue; }
      seen.set(key, { ...x, kws: new Set([x.kw]) });
    }
    window.__items = [...seen.values()].map(x => ({ ...x, kws: [...x.kws] }));
    if (opt.objects) return window.__items.length;
    return window.__items.map(x => [x.portal, x.kws.join(','), x.time, x.press, x.title, x.snip.slice(0, 120), x.url].join('\t')).join('\n');
  };

  // 포털 간 비교: 제목 유사도(글자 2개 묶음 자카드)로 같은 기사를 찾는다
  const bigrams = s => { s = (s || '').replace(/[^가-힣a-zA-Z0-9]/g, ''); const g = new Set(); for (let i = 0; i < s.length - 1; i++) g.add(s.slice(i, i + 2)); return g; };
  const sim = (a, b) => { let n = 0; a.forEach(x => { if (b.has(x)) n++; }); return n / (a.size + b.size - n || 1); };
  window.clipTitles = () => (window.__items || []).map(x => x.title);
  // known: 이미 다른 포털에서 모은 제목들 → 여기에 없는 '새 기사'만 돌려준다
  // selected: 수록할 기사 제목들 → 이 포털에서 같은 기사를 실은 매체 이름을 돌려준다 (보도건수 계산용)
  window.clipCompare = ({ known = [], selected = [], thr = 0.45 } = {}) => {
    const K = known.map(bigrams), S = selected.map(bigrams);
    const press = selected.map(() => new Set());
    const fresh = [];
    for (const x of window.__items || []) {
      const g = bigrams(x.title);
      S.forEach((s, i) => { if (sim(g, s) >= thr && x.press) press[i].add(x.press); });
      if (K.some(k => sim(g, k) >= thr)) continue;
      if (fresh.some(f => sim(g, f.g) >= thr)) { fresh.find(f => sim(g, f.g) >= thr).n++; continue; }
      fresh.push({ g, n: 1, line: [x.kws.join(','), x.time, x.press, x.title, x.snip.slice(0, 100), x.url].join('\t') });
    }
    return { fresh: fresh.map(f => f.n + '\t' + f.line).join('\n'), press: press.map(p => [...p].join(',')) };
  };
})();
