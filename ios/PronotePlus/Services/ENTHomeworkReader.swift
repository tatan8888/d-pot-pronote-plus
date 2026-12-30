import Foundation

// Reads only the rendered homework page in the user's own WebKit session.
enum ENTHomeworkReader {
    static let script = #"""
    const normalize = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
      .toLowerCase().replace(/\s+/g, ' ').trim();
    const clean = s => String(s || '').replace(/\s+/g, ' ').trim();
    const roots = [document];
    for (const frame of Array.from(document.querySelectorAll('iframe')).slice(0, 20)) {
      try { if (frame.contentDocument) roots.push(frame.contentDocument); } catch (_) {}
    }
    const links = Array.from(document.querySelectorAll('a[href]')).slice(0, 1000)
      .filter(a => !/^(?:#(?!\/)|javascript:|$)/i.test(a.getAttribute('href') || ''))
      .filter(a => /^(travail a faire|devoirs a faire|cahier de textes)$/.test(
        normalize(a.getAttribute('aria-label') || a.textContent || a.title)));
    const link = links.find(a => normalize(a.textContent).includes('travail a faire')) || links[0];
    const headings = roots.flatMap(r => Array.from(r.querySelectorAll('h1,h2,[role="heading"]')).slice(0, 80))
      .map(e => normalize(e.textContent));
    const locationText = normalize(location.pathname + ' ' + document.title);
    const entUpcoming = roots.some(r => {
      const body = normalize(r.body?.innerText || r.body?.textContent);
      return body.includes('travail a faire') && body.includes('travaux a venir');
    });
    const homeworkPage = entUpcoming || /travail.?a.?faire|devoirs.?a.?faire|homework|assignments/.test(locationText) ||
      headings.some(h => /^(travail a faire|mes devoirs|devoirs a faire|devoirs a rendre)$/.test(h));
    const months = {janvier:1,fevrier:2,mars:3,avril:4,mai:5,juin:6,juillet:7,aout:8,
      septembre:9,octobre:10,novembre:11,decembre:12};
    const weekday = '(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)';
    const dueHeading = new RegExp(
      '^Pour\\s+((?:' + weekday + '\\s+)?(?:\\d{1,2}\\s+\\p{L}+(?:\\s+20\\d{2})?|\\d{1,2}[/.]\\d{1,2}(?:[/.]20\\d{2})?))',
      'iu'
    );
    function parseDate(value, allowShort) {
      const s = normalize(value);
      let y, m, d, x;
      if ((x = s.match(/\b(20\d{2})-(\d{2})-(\d{2})\b/))) [,y,m,d] = x;
      else if ((x = s.match(/\b(\d{1,2})[/.](\d{1,2})[/.](20\d{2})\b/))) [,d,m,y] = x;
      else if ((x = s.match(/\b(\d{1,2}) (janvier|fevrier|mars|avril|mai|juin|juillet|aout|septembre|octobre|novembre|decembre)(?: (20\d{2}))?\b/))) {
        d = x[1]; m = months[x[2]]; y = x[3];
      } else if (allowShort && (x = s.match(/\b(\d{1,2})[/.](\d{1,2})\b/))) {
        d = x[1]; m = x[2];
      } else return null;
      if (!y) {
        const now = new Date();
        y = now.getFullYear();
        const candidate = new Date(+y, +m - 1, +d);
        if (candidate < new Date(now.getFullYear(), now.getMonth(), now.getDate() - 90)) y++;
      }
      const date = new Date(+y, +m - 1, +d);
      if (date.getFullYear() !== +y || date.getMonth() !== +m - 1 || date.getDate() !== +d) return null;
      return String(y) + '-' + String(m).padStart(2,'0') + '-' + String(d).padStart(2,'0');
    }
    const items = [];
    // Mon ENT Occitanie displays each assignment as "Pour lundi 4 janvier 2027
    // (donné le ...) —", followed by the subject and the assignment link.
    if (entUpcoming) {
      for (const root of roots) {
        const lines = String(root.body?.innerText || root.body?.textContent || '')
          .split(/\n+/).map(clean).filter(Boolean);
        for (let i = 0; i < lines.length; i++) {
          const match = lines[i].match(dueHeading);
          if (!match) continue;
          const date = parseDate(match[1], true);
          if (!date) continue;
          const content = [];
          for (let j = i + 1; j < lines.length; j++) {
            if (dueHeading.test(lines[j]) ||
                /^(travaux a venir|seances du jour|plus de details|travail a faire|mentions legales|accessibilite|politique de confidentialite)$/.test(normalize(lines[j]))) break;
            if (/^(fait|a faire|marquer comme fait)$/.test(normalize(lines[j]))) continue;
            if (/^[—–-]$/.test(lines[j])) continue;
            content.push(lines[j]);
          }
          if (content.length < 2) continue;
          const [subject, ...description] = content;
          const instructions = description.join('\n');
          if (!items.some(item => item.date === date && item.subject === subject && item.instructions === instructions)) {
            items.push({subject, instructions, date});
          }
        }
      }
    }
    if (homeworkPage && !items.length) {
      const candidates = roots.flatMap(r => Array.from(r.querySelectorAll(
        '[data-due-date],[data-deadline],tr,li,article,[class*="homework"],[class*="devoir"],[class*="travail-a-faire"]'
      )).slice(0, 1500));
      for (const el of candidates) {
        if (el.closest('nav,header,footer,aside,[role="navigation"]')) continue;
        const text = String(el.tagName === 'DETAILS' ? el.textContent : (el.innerText || el.textContent))
          .split(/\n+/).map(clean).filter(Boolean).join('\n');
        if (text.length < 5 || text.length > 5000) continue;
        const explicit = el.getAttribute('data-due-date') || el.getAttribute('data-deadline');
        const time = el.querySelector('time[datetime]');
        const due = normalize(text).match(/(?:pour le|a rendre le|date de remise|echeance|date limite)\s*[:：]?\s*([^|;]{1,60})/i);
        const date = parseDate(explicit || '', true) ||
          (due && parseDate(due[1], true)) ||
          (time && parseDate(time.getAttribute('datetime') || '', false));
        if (!date) continue;
        // Avoid parent containers that combine multiple homework rows.
        if (el.querySelector('[data-due-date],[data-deadline],tr,article')) continue;
        const sub = el.getAttribute('data-subject') ||
          el.querySelector('[class*="matiere"],[class*="subject"]')?.textContent || 'ENT';
        const subject = clean(sub).slice(0, 120);
        if (!items.some(i => i.date === date && i.instructions === text)) {
          items.push({subject, instructions:text, date});
        }
      }
    }
    // On the overview, the assignment link may contain only a short title.
    // Follow public-facing links on the same origin using the current session.
    const detailJobs = [];
    for (const root of roots) {
      for (const a of Array.from(root.querySelectorAll('a[href]')).slice(0, 1200)) {
        const label = clean(a.textContent || a.getAttribute('aria-label'));
        if (!label || /^(travail a faire|cahier de textes|plus de details|fait|a faire)$/.test(normalize(label))) continue;
        let url;
        try { url = new URL(a.href, location.href); } catch (_) { continue; }
        if (url.protocol !== 'https:' || url.origin !== location.origin ||
            url.pathname === location.pathname && url.search === location.search) continue;
        if (/connexion|deconnexion|logout|login|marquer|statut|supprimer|download|telecharg/i.test(url.pathname) ||
            [...url.searchParams.keys()].some(key => /token|ticket|session|code|action/i.test(key))) continue;
        const matching = items.filter(item => normalize(item.instructions.split('\n')[0]) === normalize(label));
        if (!matching.length) continue;
        let node = a.parentElement, item;
        for (let depth = 0; node && depth < 6; depth++, node = node.parentElement) {
          if (/^(BODY|MAIN|HTML|NAV|HEADER|FOOTER)$/.test(node.tagName)) break;
          const text = String(node.innerText || node.textContent);
          if (text.length > 7000) break;
          const dates = text.split('\n').map(line => clean(line).match(dueHeading)).filter(Boolean);
          if (dates.length > 1) break;
          const subject = node.getAttribute('data-subject') || text;
          const due = dates.length ? parseDate(dates[0][1], true) :
            parseDate(node.getAttribute('data-due-date') || node.getAttribute('data-deadline'), true);
          const matches = matching.filter(entry => normalize(subject).includes(normalize(entry.subject)) &&
            (!due || due === entry.date));
          if (matches.length === 1) { item = matches[0]; break; }
        }
        if (item && !detailJobs.some(job => job.item === item)) detailJobs.push({item, url: url.href});
      }
    }
    const readDetail = detail => {
      const candidates = [...detail.querySelectorAll(
        '[data-instructions], [class*="consigne"], [class*="description"], [class*="enonce"], [class*="contenu-travail"]'
      )];
      for (const heading of detail.querySelectorAll('h2,h3,h4,dt,legend,[role="heading"]')) {
        if (/^(consigne[s]?|description|enonce|contenu du travail)$/.test(normalize(heading.textContent)) &&
            heading.nextElementSibling) candidates.push(heading.nextElementSibling);
      }
      for (const element of candidates) {
        if (element.closest('nav,header,footer,aside,[role="navigation"]')) continue;
        const copy = element.cloneNode(true);
        for (const unwanted of copy.querySelectorAll('script,style,button,input,[aria-hidden="true"]')) unwanted.remove();
        for (const line of copy.querySelectorAll('br,p,li,div')) line.after(copy.ownerDocument.createTextNode('\n'));
        const content = String(copy.getAttribute('data-instructions') || copy.textContent)
          .split(/\n+/).map(clean).filter(Boolean).join('\n');
        if (content.length > 8 && content.length <= 16000) return content;
      }
      return '';
    };
    const queue = detailJobs.slice(0, 16);
    async function readDetails() {
      for (let job; (job = queue.shift());) {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 3000);
        try {
          const response = await fetch(job.url, {credentials: 'same-origin', redirect: 'error', signal: controller.signal});
          if (!response.ok || !(response.headers.get('content-type') || '').includes('text/html')) continue;
          const html = await response.text();
          if (html.length > 1500000) continue;
          const detail = new DOMParser().parseFromString(html, 'text/html');
          const instructions = readDetail(detail);
          if (instructions && normalize(instructions) !== normalize(job.item.instructions) &&
              !normalize(job.item.instructions).includes(normalize(instructions))) {
            job.item.instructions += '\n' + instructions;
          }
        } catch (_) {
          // Keep the overview when the assignment detail is unavailable.
        } finally { clearTimeout(timer); }
      }
    }
    if (queue.length) await Promise.all([readDetails(), readDetails(), readDetails(), readDetails()]);
    const empty = homeworkPage && roots.some(root => {
      const main = root.querySelector('main,[role="main"]') || root.body;
      return /aucun (?:travail|devoir)|pas de (?:travail a faire|devoir)/.test(normalize(main?.innerText || main?.textContent));
    });
    return {page:homeworkPage, empty, items:items.slice(0, 200), link:link ? link.href : null};
    """#
}
