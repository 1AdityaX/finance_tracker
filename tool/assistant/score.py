"""Scores a GGUF model on the exam, the way the app would read it.

    python3 score.py LLAMA_SERVER MODEL.gguf [--exam] [--free] [--fewshot] [--cpu] [--show]
"""
import json, re, subprocess, sys, time, urllib.request
from pathlib import Path
from grammar import grammar
from make_data import SYSTEM
here = Path(__file__).parent
server, model = sys.argv[1:3]; flags = set(sys.argv[3:])

GUIDE = '''Turn what was said about numbered bank lines into instructions, one per line, and nothing else.
Format: LINES > KIND: WHAT; with NAMES; not me; each AMOUNT; NAME pays AMOUNT; ways N; part AMOUNT; in CATEGORY
LINES are numbers, a range, all, rest, a shop or an amount. Use ? when it is about no line.
KIND is bought (they paid for something), friend (money to or from a friend), income (money nobody owes back), skip (leave out), right (the guess is right), change (fix part of it), unclear.
Leave out what was not said. Copy names and amounts exactly.'''
SHOTS = [('4 was pizza with Asha and Bala, 6 skip','4 > bought: pizza; with Asha, Bala\n6 > skip'),
 ('2 rent, 5000 each me Asha Bala','2 > bought: rent; with Asha, Bala; each 5000'),
 ('3 Asha ne wapas kiya, 5 from uncle','3 > friend: Asha\n5 > income: uncle'),
 ('7 is ticket for Bala, not me. rest are right','7 > bought: ticket; with Bala; not me\nrest > right'),
 ('8 was also with Asha, 9 no idea','8 > change; with Asha\n9 > unclear'),('hello','? > unclear')]

def parse(text):
    """Instructions as {line: [fields]}, in an order that doesn't matter."""
    out = []
    for line in text.strip().split('\n'):
        m = re.match(r'\s*(.+?)\s*>\s*(\w+)(?::\s*([^;]*))?(.*)$', line)
        if not m: out.append(('bad',line)); continue
        refs, kind, what, rest = m.groups()
        f = {'with':frozenset(),'pays':frozenset()}
        for part in [p.strip() for p in rest.split(';') if p.strip()]:
            if part == 'not me': f['not me'] = True
            elif ' pays ' in part: a,b = part.rsplit(' pays ',1); f['pays'] |= {(a.lower(),b)}
            else:
                k,_,v = part.partition(' ')
                f[k] = frozenset(x.strip().lower() for x in v.split(',')) if k=='with' else v.lower()
        f['with'] |= {a for a,_ in f['pays'] if a != 'me'}  # the app adds whoever pays
        rs = []
        for r in refs.split(','):
            r = r.strip().lower(); a = re.match(r'(\d+)-(\d+)$', r)
            rs += [str(x) for x in range(int(a[1]),int(a[2])+1)] if a else [r]
        for r in rs: out.append((r, kind.lower(), (what or '').strip().lower(), tuple(sorted((k,str(sorted(v)) if isinstance(v,frozenset) else str(v)) for k,v in f.items() if v))))
    return out

STOP = set('a an the my for of was is and in to from tha thi'.split())
def words(s): return {re.sub('s$','',w) for w in re.findall(r'\w+', s) if w not in STOP}
def same_what(kind, a, b):
    if kind == 'skip': return True               # only a remark
    if kind == 'friend': return a == b
    return a == b or (bool(words(a) & words(b)) if words(a) and words(b) else a == b)
def compare(want, got):
    """(everything right, lines right, lines wanted, lines wrong but believable)"""
    key = lambda i: (i[0], i[3])
    w, g = list(want), list(got); ok = 0; wrong = 0
    for i in list(w):
        hit = next((j for j in g if j[0]==i[0] and j[1]==i[1] and j[3]==i[3] and same_what(i[1],i[2],j[2])), None)
        if hit: ok += 1; w.remove(i); g.remove(hit)
    wrong = sum(1 for j in g if j[0] not in ('bad','?') and j[1] != 'unclear')
    return (not w and not g, ok, len(want), wrong)

port = 8199
cmd = [server,'-m',model,'--port',str(port),'-c','4096','--no-webui','--jinja'] + (['-ngl','0','-t','4'] if '--cpu' in flags else ['-ngl','99'])
p = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
def call(msgs, said):
    body = {'messages':msgs,'temperature':0,'max_tokens':400,'cache_prompt':True,'chat_template_kwargs':{'enable_thinking':False}}
    if '--free' not in flags: body['grammar'] = grammar(said)
    r = urllib.request.Request(f'http://127.0.0.1:{port}/v1/chat/completions', json.dumps(body).encode(), {'Content-Type':'application/json'})
    return json.load(urllib.request.urlopen(r, timeout=120))
try:
    for _ in range(120):
        try: urllib.request.urlopen(f'http://127.0.0.1:{port}/health', timeout=1); break
        except Exception: time.sleep(.5)
    def run(name, items):
        full=ok=n=wrong=0; t=time.time(); toks=0
        for said, want in items:
            msgs = [{'role':'system','content':GUIDE if '--fewshot' in flags else SYSTEM}]
            if '--fewshot' in flags:
                for a,b in SHOTS: msgs += [{'role':'user','content':a},{'role':'assistant','content':b}]
            r = call(msgs+[{'role':'user','content':said}], said); got = r['choices'][0]['message'].get('content') or ''; toks += r['usage']['completion_tokens']
            f,a,b,w = compare(parse(want), parse(got)); full+=f; ok+=a; n+=b; wrong+=w
            if '--show' in flags and not f: print(f'  {said!r}\n    want {want!r}\n    got  {got.strip()!r}')
        print(f'{name}: whole message right {full}/{len(items)} = {full/len(items):.0%} | lines right {ok}/{n} = {ok/n:.0%} | wrong but believable {wrong} | {toks/len(items):.0f} tokens each, {time.time()-t:.0f}s')
    def written(name): return [(a.strip(), '\n'.join(x.strip() for x in b.strip().split(' / '))) for a,b in (l.rstrip('\n').split('|||') for l in open(here/name) if '|||' in l and l[0] != '#')]
    run('practice', written('practice.txt'))
    if '--exam' in flags: flags.discard('--show'); run('exam', written('exam.txt'))
    data = [f for f in flags if f.startswith('--data=')]
    if data: run('held-out made-up', [(j['messages'][1]['content'], j['messages'][2]['content']) for j in map(json.loads, open(data[0][7:]))])
finally: p.terminate()
