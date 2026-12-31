"""Turn Decade's guides (re/guides/decade.txt, the format is explained at its top) into the guides dgserver ships
(server/internal/dgserver/guideseed/decade.json, --guides-seed), within the guide limits (server/internal/guides).

    python3 -I re/scripts/guide_seed.py re/guides/decade.txt <dgitems.json> server/internal/dgserver/guideseed/decade.json
    python3 -I re/scripts/guide_seed.py --check re/guides/decade.txt <dgitems.json> <guides-text dir>

--check compares every guide with the written one (guides-text/<shaper>-<role>.md): the items of its item sections,
the loadout code, the skill order's letters and the spells. It prints what differs and ends with 1 if anything does.
"""
import json, os, re, sys

PC = {'amarynth': 'TidalQueen', 'ashabel': 'Dancer', 'basko': 'Enforcer', 'cerulean': 'Warden',
      'desecrator': 'Desecrator', 'dibs': 'Dreamer', 'faris': 'Golem', 'fenmore': 'Alpha', 'flin': 'HuTank',
      'freia': 'Survivor', 'kahgen': 'Raider', 'kel': 'Shepherd', 'kensu': 'Savage', 'kindra': 'ShadowAssassin',
      'kingofmasks': 'KingOfMasks', 'lillin': 'Planeswalker', 'marah': 'Druid', 'mikella': 'MerchantPrincess',
      'mina': 'Doll', 'moya': 'Otter', 'nissa': 'HighHuntress', 'petrus': 'Artificer', 'raina': 'Guardian',
      'renzo': 'Sculptor', 'rezen': 'Weaver', 'ronan': 'Outlaw', 'sakari': 'SnowQueen', 'salous': 'Penitent',
      'tess': 'SkyCaptain', 'varion': 'Gunman', 'vex': 'Creature', 'viridian': 'DeepOne', 'viyana': 'BloodMage',
      'voluc': 'WarlockKnight', 'zalgus': 'LoreMaster', 'zeri': 'Artist'}
ROLES = ('Hunter', 'Gladiator', 'Tactician', 'Predator')
MAX_SEC, MAX_ITEMS, MAX_SEC_TITLE, MAX_TIP, MAX_NOTE, MAX_DESC, MAX_TITLE = 12, 12, 24, 120, 80, 200, 40
MAX_SPELLS, MAX_CODE, MAX_PAGE, MAX_LOADOUTS = 6, 48, 32, 8
SPELLS = {'Blink', 'Blitz', 'Vanquish', 'Wither', 'Dispel', 'Bastion', 'Stasis', 'Drain', 'Tailwind'}
ULT = (6, 11, 16)


class Bad(Exception):
    pass


def text(s, n, what):
    s = s.strip()
    if len(s) > n:
        raise Bad('%s is %d characters, over %d: %s' % (what, len(s), n, s))
    if re.search(r'[<>\t]', s):
        raise Bad('%s has markup: %s' % (what, s))
    return s


def levels(spec):
    """"Q W Q E | Q W E": the first levels as written, then each skill to its rank in turn; R at 6, 11 and 16. A skill
    takes at most one rank per two levels, so a full one waits and the next in line goes ahead."""
    first, _, rest = spec.partition('|')
    first, phases = first.split(), [(p[0], int(p[1:] or 5)) for p in rest.split()]
    n, out = {'Q': 0, 'W': 0, 'E': 0}, ''
    for lv in range(1, 19):
        if lv in ULT:
            out += 'R'
            continue
        k = first.pop(0) if first else next((s for s, top in phases if n[s] < min(top, (lv + 1) // 2)), None)
        if k is None:
            raise Bad('levels: nothing left to take at level %d: %s' % (lv, spec))
        n[k] += 1
        out += k
    if any(v != 5 for v in n.values()):
        raise Bad('levels: not every skill ends at 5: ' + spec)
    return out


def items_of(s, by_name):
    out = []
    for m in re.finditer(r'\s*(?:(\d+)x\s+)?([^,\[\]]+?)\s*(?:\[([^\]]*)\])?\s*(?:,|$)', s):
        k = m.group(2).lower()
        if k not in by_name:
            raise Bad('no item "%s"' % m.group(2))
        it = {'id': by_name[k]}
        if m.group(3):
            it['note'] = text(m.group(3), MAX_NOTE, 'note')
        out += [dict(it) for _ in range(int(m.group(1) or 1))]
    return out


def parse(path, by_name):
    guides, g = [], None
    for no, raw in enumerate(open(path, encoding='utf-8'), 1):
        line = raw.strip()
        if not line or line[0] == '#':
            continue
        try:
            if line[0] == '@':
                head, title = line[1:].split('|')
                shaper, role = head.split()
                if role not in ROLES:
                    raise Bad('no role ' + role)
                g = {'shaper': PC[shaper], 'role': role, 'title': text(title, MAX_TITLE, 'title'), 'vis': 'public', 'sec': []}
                guides.append((shaper, g))
            elif line[0] == '-':
                name, _, rest = line[1:].partition(' = ')
                its, _, tip = rest.partition(' | ')
                sec = {'t': text(name, MAX_SEC_TITLE, 'section'), 'items': items_of(its, by_name)}
                if tip:
                    sec['tip'] = text(tip, MAX_TIP, 'tip')
                if not 0 < len(sec['items']) <= MAX_ITEMS:
                    raise Bad('%d items' % len(sec['items']))
                g['sec'].append(sec)
                if len(g['sec']) > MAX_SEC:
                    raise Bad('over %d sections' % MAX_SEC)
            else:
                key, val = line.split(None, 1)
                if key == 'loadout':
                    name, _, code = val.partition(' = ')
                    pages = g.setdefault('loadouts', [])
                    pages.append({'name': text(name, MAX_PAGE, 'page name'), 'code': text(code, MAX_CODE, 'code')})
                    if len(pages) > MAX_LOADOUTS:
                        raise Bad('over %d loadouts' % MAX_LOADOUTS)
                    g['loadout'] = pages[0]['code']
                elif key == 'was':
                    g['was'] = val
                elif key == 'desc':
                    g['desc'] = text(val, MAX_DESC, 'desc')
                elif key == 'skill':
                    g['skill'] = val.split()
                    if sorted(g['skill']) != ['E', 'Q', 'W']:
                        raise Bad('skill needs Q, W and E once each')
                elif key == 'levels':
                    g['levels'] = levels(val)
                elif key == 'spells':
                    g['spells'] = val.split(', ')
                    if len(g['spells']) > MAX_SPELLS or not set(g['spells']) <= SPELLS:
                        raise Bad('spells')
                else:
                    raise Bad('what is "%s"?' % key)
        except (Bad, KeyError, ValueError, IndexError) as e:
            sys.exit('%s:%d: %s' % (path, no, e))
    return guides


def written(path, by_name):
    """Every item name of the written guide's item sections (Starting Items up to Loadout), its codes, skill, spells."""
    parts, head = {}, ''
    lines = open(path, encoding='utf-8').read().split('## Playstyle')[0].splitlines()
    sections = []  # (label, items) of each line that lists items
    for l in lines[2:]:
        if l.startswith('## '):
            head = l[3:].strip()
        elif l.strip():
            parts.setdefault(head, []).append(l.strip())
            if not re.match(r'loadout|skill order|spellbook|jungle combo|item notes|build notes|build tips', head, re.I):
                low = re.sub(r'^\*\*(.*?):\*\*', r'\1:', l.strip())
                # advice, not picks: a line under a list (one that starts with an item is a list of its own), and
                # words in brackets, other than "(or Oppression)"
                m = re.match(r'-\s+\W*([A-Z][a-z]+)\W+for\b', low)
                if m and m.group(1).lower() in by_name:
                    sections.append((head, '', [by_name[m.group(1).lower()]]))
                    continue
                if low.startswith('-'):
                    continue
                low = re.sub(r'\((?!or [A-Z])[^)]*\)', '', low)
                label, _, rest = low.partition(':') if ':' in low else ('', '', low)
                sections.append((head, label, [by_name[w.lower()] for w in re.findall(r'\b[A-Z][a-z]+(?: Potion)?\b', rest)
                                               if w.lower() in by_name]))
    return parts, sections


def check(guides, folder, by_name):
    bad, seen = 0, {}
    for shaper, g in guides:
        seen.setdefault((shaper, g['role'].lower()), []).append(g)
    files = {tuple(f[:-3].rsplit('-', 1)) for f in os.listdir(folder)
             if f.endswith('.md') and f[:-3].rsplit('-', 1)[-1].capitalize() in ROLES}
    for miss in sorted(files ^ set(seen)):
        print('%s %s: only on one side' % miss)
        bad += 1
    for key in sorted(files & set(seen)):
        parts, sections = written(os.path.join(folder, '%s-%s.md' % key), by_name)
        gs = seen[key]
        rows = [(s['t'].split()[0], {i['id'] for i in s['items']}) for g in gs for s in g['sec']]
        say = lambda m: print('%s %s: %s' % (key + (m,)))
        # a written list must be one section of the guide with just these items, or sections of one name that split it
        for head, label, want in sections:
            want = set(want)
            split = set().union(*(r for t, r in rows if t in (head.split()[0], (label or head).split()[0]) and r <= want))
            # small lists share a section ("CC and Heal Debuff"); each item's note names its list
            name = re.sub(r' (Options|Items?)\b', '', label or head).strip()
            noted = {i['id'] for g in gs for s in g['sec'] for i in s['items'] if name in i.get('note', '').split(':')[0].split(' / ')}
            one = [w for h, _, w in sections if h == head]  # "- Rage for tank shred": the lines make one section
            if want and split != want and noted != want and want not in [r for _, r in rows] and set(sum(one, [])) not in [r for _, r in rows]:
                say('no section with exactly %s (%s %s)' % (', '.join(want), head, label))
                bad += 1
        have, want = {i for _, r in rows for i in r}, {i for _, _, s in sections for i in s}
        if have != want:
            say('items differ: %s' % sorted(have ^ want))
            bad += 1
        body = '\n'.join(l for h, ls in parts.items() if h.lower().startswith('loadout code') for l in ls)
        book = [s for s in re.findall(r'[A-Z][a-z]+', parts.get('Spellbook', [''])[0]) if s in SPELLS]
        if set(re.findall(r'`(\S+)`', body)) != {p['code'] for g in gs for p in g['loadouts']}:
            say('loadout codes differ')
            bad += 1
        for g in gs:
            if [s for s in book if s in g.get('spells', [])] != g.get('spells') or len(g['spells']) < min(MAX_SPELLS, len(book)):
                say('spells: written %s, guide %s' % (book, g.get('spells')))
                bad += 1
        order = re.findall(r'\b[QWE]\b', parts['Skill Order'][0])[:3]
        # the written order is what to max, or what to take first (Zalgus: "Take W first, then max Q, then E")
        if order not in (gs[0]['skill'], list(gs[0].get('levels', '')[:3])):
            say('skill order: written %s, guide %s' % (order, gs[0]['skill']))
            bad += 1
    return bad


def main(argv):
    checking = argv[:1] == ['--check']
    src, items_json, out = argv[1:] if checking else argv
    data = json.load(open(items_json, encoding='utf-8'))
    items = data['items'] if isinstance(data, dict) else data
    by_name = {i['name'].lower(): i['id'] for i in items if i.get('kind') != 'spell'}
    guides = parse(src, by_name)
    if checking:
        bad = check(guides, out, by_name)
        print(len(guides), 'guides,', bad, 'differences')
        sys.exit(1 if bad else 0)
    with open(out, 'w', encoding='utf-8', newline='\n') as fh:
        # the game gets one loadout per guide, the first (Decade: several are confusing); the source keeps the others
        json.dump([dict(g, loadouts=g['loadouts'][:1]) if 'loadouts' in g else g for _, g in guides], fh, ensure_ascii=False, indent=1)
        fh.write('\n')
    print(len(guides), 'guides for', len({s for s, _ in guides}), 'Shapers ->', out)


if __name__ == '__main__':
    main(sys.argv[1:])
