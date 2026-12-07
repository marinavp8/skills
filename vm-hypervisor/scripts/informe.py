#!/usr/bin/env python3
"""HTML que agrupa la actividad de vm.sh y el consumo de la sesión de Claude Code (llamadas, tokens, tools).
Solo agrega cifras: no incluye salidas de comandos ni respuestas del modelo."""
import argparse, glob, html, json, os, re
from collections import Counter, defaultdict
from datetime import datetime

ap = argparse.ArgumentParser()
ap.add_argument('--raiz', default=os.path.expanduser('~/.vm-hypervisor'))
ap.add_argument('--vm', required=True)
ap.add_argument('--salida', required=True)
ap.add_argument('--sesion', help='transcript .jsonl; por defecto el de $CLAUDE_CODE_SESSION_ID')
a = ap.parse_args()
e = lambda v: html.escape(str(v))
num = lambda n: f'{n:,}'.replace(',', '.')
dur = lambda s: f'{int(s)} s' if s < 60 else f'{int(s)//60} min {int(s)%60:02d} s'

def read_jsonl(path):
    out = []
    try:
        with open(path, errors='replace') as f:
            for line in f:
                try: out.append(json.loads(line))
                except ValueError: pass      # línea a medio escribir
    except OSError:
        pass
    return out

def table(head, rows, empty='Sin datos.'):
    if not rows: return f'<p class="mu">{e(empty)}</p>'
    h = ''.join(f'<th>{e(c)}</th>' for c in head)
    b = ''.join('<tr>' + ''.join(f'<td>{e(c)}</td>' for c in r) + '</tr>' for r in rows)
    return f'<div class="card"><table><tr>{h}</tr>{b}</table></div>'

def kpis(items):
    return '<div class="grid">' + ''.join(f'<div class="card"><b>{e(v)}</b><span class="mu">{e(l)}</span></div>' for v, l in items) + '</div>'

# ---------- actividad de la skill ----------
ev = read_jsonl(f'{a.raiz}/actividad/{a.vm}.jsonl')
runs, phases, calls = {}, [], defaultdict(lambda: [0, 0, 0])
for x in ev:
    r = runs.setdefault(x['run'], {'ts': x['ts'], 'accion': x['accion'], 'seg': None, 'rc': None, 'llamadas': 0})
    if x['tipo'] == 'fin': r['seg'], r['rc'] = x['seg'], x['rc']
    elif x['tipo'] == 'fase': phases.append([x['ts'][:19].replace('T', ' '), x['accion'], x['nombre'], dur(x['seg']), 'ok' if x['rc'] == 0 else f'FALLO (rc={x["rc"]})'])
    elif x['tipo'] == 'llamada':
        r['llamadas'] += 1
        c = calls[x['nombre']]; c[0] += 1; c[1] += x['seg']; c[2] += x['rc'] != 0
run_rows = [[r['ts'][:19].replace('T', ' '), r['accion'], '—' if r['seg'] is None else dur(r['seg']),
             'en curso' if r['rc'] is None else ('ok' if r['rc'] == 0 else f'FALLO (rc={r["rc"]})'), r['llamadas']] for r in runs.values()]

recap = []
try:
    for line in open(f'{a.raiz}/actividad/{a.vm}-ansible.log', errors='replace'):
        m = re.search(r'\| \S+\s+: (ok=\d+.*)', line)
        if m: recap.append(dict(p.split('=') for p in m[1].split()))
except OSError:
    pass
ansible_rows = [[r.get(k, '0') for k in ('ok', 'changed', 'failed', 'unreachable', 'skipped')] for r in recap[-1:]]

checks = []
res = sorted(glob.glob(f'{a.raiz}/{a.vm}/evidencias/*/RESUMEN.md'))
if res:
    for line in open(res[-1]):
        c = [p.strip() for p in line.split('|')[1:-1]]
        if len(c) == 3 and c[2].endswith('.txt'): checks.append(c[:2])

# ---------- sesión de Claude Code ----------
src = a.sesion
sid = os.environ.get('CLAUDE_CODE_SESSION_ID', '')
if not src and re.fullmatch(r'[\w-]+', sid):
    found = glob.glob(os.path.expanduser(f'~/.claude/projects/*/{sid}.jsonl'))
    src = found[0] if found else None
rows = read_jsonl(src) if src else []

def secretless(t):
    t = re.sub(r'[\w.+-]+@[\w-]+\.[\w.-]+', '[usuario@host]', t)
    return re.sub(r'(?i)(password|passwd|token|secret|api[_-]?key)(\s*[=:]\s*)\S+', r'\1\2[oculto]', t)

turns, msgs, uses, failed = [], {}, {}, set()
for d in rows:
    if d.get('isSidechain') or d.get('isMeta'): continue
    if d.get('type') == 'user':
        c = d['message']['content']
        if isinstance(c, list):
            failed |= {b['tool_use_id'] for b in c if b.get('type') == 'tool_result' and b.get('is_error')}
            c = ' '.join(b.get('text', '') for b in c if b.get('type') == 'text')
        c = c.strip()
        if c and not c.startswith(('<', '[', 'Tool loaded')) and not d.get('isCompactSummary'):
            turns.append({'text': secretless(' '.join(c.split()))[:90], 'ids': [], 'tools': [], 'start': d.get('timestamp'), 'end': d.get('timestamp')})
    elif d.get('type') == 'assistant':
        if not turns: turns.append({'text': '(antes de la primera petición)', 'ids': [], 'tools': [], 'start': d.get('timestamp'), 'end': d.get('timestamp')})
        m, t = d['message'], turns[-1]
        if m['id'] not in msgs: t['ids'].append(m['id'])
        # un mensaje ocupa varias líneas: se cuenta una vez, con su último uso
        msgs[m['id']] = {'u': m.get('usage') or msgs.get(m['id'], {}).get('u', {}), 'model': m.get('model', '?')}
        t['end'] = d.get('timestamp')
        for b in m.get('content', []):
            if b.get('type') == 'tool_use' and b['id'] not in uses:
                uses[b['id']] = b; t['tools'].append(b['id'])

KEYS = ('input_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens', 'output_tokens')
def tokens(ids): return [sum(msgs[i]['u'].get(k, 0) or 0 for i in ids) for k in KEYS]
def seconds(t):
    p = lambda s: datetime.fromisoformat(s.replace('Z', '+00:00'))
    return (p(t['end']) - p(t['start'])).total_seconds() if t['start'] and t['end'] else 0

turn_rows = [[i + 1, t['text'], len(t['ids']), len(t['tools']), len(failed & set(t['tools']))] + [num(v) for v in tokens(t['ids'])] + [dur(seconds(t))]
             for i, t in enumerate(turns) if t['ids']]
tot = tokens(list(msgs))
tool_count = Counter(u['name'] for u in uses.values())
tool_fail = Counter(uses[i]['name'] for i in failed if i in uses)
skills = Counter(u['input'].get('skill', '?') for u in uses.values() if u['name'] == 'Skill')
by_model = defaultdict(list)
for i, m in msgs.items():
    if m['model'] != '<synthetic>': by_model[m['model']].append(i)
ctx = sum(tot[:3])

if rows:
    claude = (kpis([(num(len(msgs)), 'llamadas al modelo'), (num(len(uses)), 'llamadas a herramientas'), (num(len(failed & set(uses))), 'con error'),
                    (num(tot[3]), 'tokens de salida'), (num(ctx), 'tokens de entrada (con caché)'), (f'{100 * tot[2] // ctx if ctx else 0} %', 'leído de caché')])
      + '<h3>Por petición</h3>' + table(['#', 'Petición', 'Modelo', 'Tools', 'Errores', 'Entrada', 'Caché escrita', 'Caché leída', 'Salida', 'Duración'], turn_rows)
      + '<h3>Por herramienta</h3>' + table(['Herramienta', 'Llamadas', 'Errores'], [[n, c, tool_fail[n]] for n, c in tool_count.most_common()])
      + '<h3>Por modelo</h3>' + table(['Modelo', 'Llamadas', 'Entrada', 'Caché escrita', 'Caché leída', 'Salida'], [[m, len(ids)] + [num(v) for v in tokens(ids)] for m, ids in by_model.items()])
      + '<h3>Skills invocadas</h3>' + table(['Skill', 'Veces'], list(skills.items()), 'Ninguna.'))
else:
    claude = '<p class="mu">No hay transcript: se ha ejecutado fuera de Claude Code. Usa --sesion para indicarlo.</p>'

page = f'''<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Actividad de {e(a.vm)}</title><style>
:root{{--bg:#f6f7f9;--card:#fff;--tx:#1b2330;--mu:#5d6b7e;--ln:#dde2ea}}
@media(prefers-color-scheme:dark){{:root{{--bg:#0f1319;--card:#171d26;--tx:#e6eaf0;--mu:#94a1b3;--ln:#2a3341}}}}
body{{margin:0;background:var(--bg);color:var(--tx);font:14px/1.5 system-ui,sans-serif}}main{{max-width:1100px;margin:auto;padding:30px 18px 60px}}
h2{{margin:32px 0 8px}}.mu{{color:var(--mu)}}.card{{background:var(--card);border:1px solid var(--ln);border-radius:10px;padding:12px 14px;overflow-x:auto}}
.grid{{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:10px}}.grid b{{display:block;font-size:22px}}
table{{width:100%;border-collapse:collapse}}td,th{{text-align:left;padding:5px 8px;border-bottom:1px solid var(--ln);vertical-align:top}}
</style></head><body><main>
<h1>Actividad de {e(a.vm)}</h1><p class="mu">Generado el {datetime.now():%d/%m/%Y %H:%M}. Es una instantánea: no incluye lo que ocurra después.</p>
<h2>Skill vm-hypervisor</h2>
{kpis([(len(runs), 'ejecuciones'), (sum(c[0] for c in calls.values()), 'llamadas SSH/SCP de vm.sh'), (f'{sum(c[1] == "OK" for c in checks)}/{len(checks)}' if checks else '—', 'comprobaciones de la última validación')])}
<h3>Ejecuciones</h3>{table(['Inicio', 'Acción', 'Duración', 'Resultado', 'Llamadas'], run_rows, 'No hay actividad registrada.')}
<h3>Fases</h3>{table(['Fin', 'Acción', 'Fase', 'Duración', 'Resultado'], phases)}
<h3>Llamadas remotas</h3>{table(['Tipo', 'Llamadas', 'Tiempo total', 'Con error'], [[n, c[0], dur(c[1]), c[2]] for n, c in sorted(calls.items())])}
<p class="mu">No incluye las conexiones de Ansible ni las del script de evidencias. Los errores durante la espera de SSH son reintentos normales.</p>
<h3>Ansible (último recap)</h3>{table(['ok', 'changed', 'failed', 'unreachable', 'skipped'], ansible_rows)}
<h3>Validación</h3>{table(['Comprobación', 'Resultado'], checks, 'Sin validación disponible (¿máquina borrada?).')}
<h2>Sesión de Claude Code</h2>
<p class="mu">Toda la sesión actual, no solo lo relativo a esta máquina. No incluye subagentes ni coste en dinero.</p>
{claude}
</main></body></html>'''
os.makedirs(os.path.dirname(os.path.abspath(a.salida)), exist_ok=True)
with open(a.salida, 'w') as f: f.write(page)
print(f'Informe: {a.salida} · {len(runs)} ejecuciones · {len(msgs)} llamadas al modelo · {len(uses)} tool calls')
