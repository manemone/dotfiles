# quality.py の出力を、PR の規模（追加行数+削除行数）の帯ごとに、実装途中の compact の有無で比べる
# （ADR DOC-2610142337 §4・§8）。compact をする PR は大きい作業に偏るので、規模を揃えないと比べられない。
# 使い方: python3 -I quality.py > q.txt; python3 -I quality_sum.py q.txt [締め YYYY-MM-DD か YYYY-MM-DDTHH:MM:SSZ]
# 締めより前に作られた PR だけを数える。締めには quality.py を回し始めた時刻を渡す（それより後に作られた PR を
# 外し、比べる PR の集合を固定するため）。固定されるのは集合だけで、投稿数・指摘数・規模は回した時点の gh の値。
# 同じ PR を指す行（改名前のリポ名を含む）は1本に数える。投稿数か指摘数が "-" の行は除く。
import json,subprocess,sys,statistics as st
until=sys.argv[2] if len(sys.argv)>2 else '9999-12-31'
if len(until)==10: until+='T00:00:00Z'
def gh(*a):
    for _ in range(3):
        r=subprocess.run(['gh',*a],capture_output=True,text=True,timeout=300)
        if r.returncode==0: return json.loads(r.stdout)
    sys.exit('gh failed: '+' '.join(a)+'\n'+r.stderr)
rows=[l.split() for l in open(sys.argv[1]).read().splitlines()[1:]]
canon={};size={}
for repo in sorted({r[1].split('#')[0] for r in rows}):
    canon[repo]=gh('repo','view',repo,'--json','nameWithOwner')['nameWithOwner']
    if canon[repo] in {k[0] for k in size}: continue
    for p in gh('pr','list','--repo',canon[repo],'--state','all','--limit','5000','--json','number,additions,deletions,createdAt'):
        if p['createdAt']<until: size[(canon[repo],p['number'])]=p['additions']+p['deletions']
seen=set();data=[]
for s,pr,mid,tot,rv,ic in rows:
    repo,n=pr.split('#');key=(canon[repo],int(n))
    if key in seen or rv=='-' or ic=='-' or key not in size: continue
    seen.add(key);data.append((key[0],size[key],int(mid)>0,int(rv),int(ic)))
bins=[(0,100),(100,400),(400,1000),(1000,3000),(3000,10**9)]
def line(label,v):
    a=[x for x in v if not x[2]];b=[x for x in v if x[2]]
    m=lambda u,i:st.mean(x[i] for x in u) if u else 0
    r=lambda i:f"{m(b,i)/m(a,i):.2f}" if a and b and m(a,i) else '-'
    print(f"{label:30} {len(a):5} {m(a,3):6.2f} {m(a,4):6.2f} | {len(b):5} {m(b,3):6.2f} {m(b,4):6.2f} | {r(3):>5} {r(4):>5}")
print(f"PR {len(data)} 本（compact 有り {sum(x[2] for x in data)} 本）。規模の中央値 無し/有り:",
      st.median(x[1] for x in data if not x[2]),'/',st.median(x[1] for x in data if x[2]) if any(x[2] for x in data) else '-')
print(f"{'帯（行）':30} {'無し':>5} {'投稿':>6} {'指摘':>6} | {'有り':>5} {'投稿':>6} {'指摘':>6} | 比:投稿 指摘")
line('全体',data)
for lo,hi in bins: line(f"{lo}-{hi if hi<10**9 else ''}",[x for x in data if lo<=x[1]<hi])
print('リポ別（有り・無しとも 3 本以上の帯だけ）')
for repo in sorted({x[0] for x in data}):
    for lo,hi in bins:
        v=[x for x in data if x[0]==repo and lo<=x[1]<hi]
        if sum(x[2] for x in v)>=3 and sum(not x[2] for x in v)>=3: line(f"{repo} {lo}-{hi if hi<10**9 else ''}",v)
