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
    const empty = homeworkPage && roots.some(root => {
      const main = root.querySelector('main,[role="main"]') || root.body;
      return /aucun (?:travail|devoir)|pas de (?:travail a faire|devoir)/.test(normalize(main?.innerText || main?.textContent));
    });
    return {page:homeworkPage, empty, items:items.slice(0, 200), link:link ? link.href : null};
    """#
}
