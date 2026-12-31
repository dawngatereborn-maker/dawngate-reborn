"""Tells where match stutters come from: the match host, the network or the player's own PC. Only reads logs.

  python -I stutter_report.py <server log or folder> [more logs or folders]

Server log   LABS_CLIENT_FPS lines: what each client counted in a match. FC00..FC15 = pictures by length in steps of
             10 ms (the game: floor(ms * 0.1)), the last box takes everything longer.
dgsim.log    "timing:" (server steps) and "net:" (resends, loss, ping) per match minute.
No names, addresses or account ids are printed: players are numbered per file.
"""
import os
import re
import sys

MIN_FRAMES = 2000  # fewer pictures = no real match


def files(args):
    for a in args:
        if os.path.isdir(a):
            for d, _, names in os.walk(a):
                for n in sorted(names):
                    if n.lower().endswith(('.log', '.txt')):
                        yield os.path.join(d, n)
        else:
            yield a


def num(pat, line, default=0.0):
    m = re.search(pat, line)
    return float(m.group(1)) if m else default


def host_minute(rows, line):
    m = re.search(r'\] (timing|net): minute (-?\d+)', line)
    if not m or int(m.group(2)) < 0:
        return
    r = rows.setdefault(int(m.group(2)), {})
    if m.group(1) == 'timing':
        r['step'] = num(r'duration .*?max ([\d.]+) ms', line)
        r['late'] = int(num(r'; late (\d+)', line))
        r['behind'] = int(num(r'behind (\d+)', line))
        r['spikes'] = int(num(r'spikes (\d+)', line))
        r['gap'] = num(r'interval .*?max ([\d.]+) ms', line)
        r['worst'] = (re.search(r'\(step ([^)]*)\)', line) or [None, '?'])[1]
    else:
        r['resends'] = int(num(r'(\d+) resends', line))
        r['sent'] = int(num(r'; (\d+) sent', line))
        r['loss'] = num(r'loss max ([\d.]+) %', line)
        r['ping'] = int(num(r'ping \d+ \(max (\d+)\)', line))


def verdict(r):
    out = []
    if r.get('behind') or r.get('spikes') or r.get('gap', 0) > 100:
        out.append('SERVER')
    if r.get('loss', 0) >= 2 or r.get('resends', 0) > max(20, 0.01 * r.get('sent', 0)):
        out.append('NETWORK')
    return '+'.join(out)


def main(argv):
    if not argv:
        print(__doc__)
        return 2
    for path in files(argv):
        rows, clients, who = {}, [], {}
        with open(path, encoding='utf-8', errors='replace') as f:
            for line in f:
                if '] timing: minute' in line or '] net: minute' in line:
                    host_minute(rows, line)
                elif 'LABS_CLIENT_FPS' in line:
                    d = dict(re.findall(r'\b([A-Z0-9]{4})=(\S*)', line))
                    fc = [int(d.get('FC%02d' % i, 0) or 0) for i in range(16)]
                    if sum(fc) >= MIN_FRAMES:
                        p = who.setdefault(d.get('NUID') or d.get('PEID') or '?', len(who) + 1)
                        clients.append((line[:8], p, d, fc))
        if not rows and not clients:
            continue
        print('\n== ' + os.path.basename(path))
        if clients:
            print('   time      player  match       FPS  over 50 ms  over 100 ms  over 150 ms  card, size')
        for t, p, d, fc in clients:
            s50, s100, s150 = sum(fc[5:]), sum(fc[10:]), fc[15]
            print(f"   {t}  P{p:<6} {d.get('MTCH', '?'):>5} {float(d.get('FPSA', 0) or 0):>9.0f}  {s50:>10}  {s100:>11}  {s150:>11}"
                  f"  {d.get('CARD', '?')}, {d.get('RESG', '?')}{'   <- PLAYER PC' if s100 > 5 else ''}")
        bad = [(m, r, verdict(r)) for m, r in sorted(rows.items()) if verdict(r)]
        if rows:
            print(f'   host: {len(rows)} match minutes, {len(bad)} with trouble; longest step '
                  f"{max(r.get('step', 0) for r in rows.values()):.1f} ms, longest gap {max(r.get('gap', 0) for r in rows.values()):.0f} ms, "
                  f"resends {sum(r.get('resends', 0) for r in rows.values())}, worst loss {max(r.get('loss', 0) for r in rows.values()):.1f} %, "
                  f"worst ping {max(r.get('ping', 0) for r in rows.values())} ms")
        for m, r, v in bad:
            print(f"      minute {m:>3}: {v}: steps behind {r.get('behind', 0)}, spikes {r.get('spikes', 0)}, longest step {r.get('step', 0):.0f} ms "
                  f"({r.get('worst', '?')}), gap {r.get('gap', 0):.0f} ms, resends {r.get('resends', 0)} of {r.get('sent', 0)}, loss {r.get('loss', 0):.1f} %, ping {r.get('ping', 0)} ms")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
