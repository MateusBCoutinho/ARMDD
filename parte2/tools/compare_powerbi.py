from pathlib import Path
import argparse,json,math
root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser()
parser.add_argument('--sql',type=Path,default=root/'evidence/analyses_results.json')
parser.add_argument('--dax',type=Path,default=root/'evidence/powerbi_dax_results.json')
parser.add_argument('--output',type=Path,default=root/'evidence/powerbi_validation.json')
args=parser.parse_args()
sql=json.loads(args.sql.read_text(encoding='utf-8-sig'))
dax=json.loads(args.dax.read_text(encoding='utf-8-sig'))
catalog=json.loads((root/'docs/analyses_catalog.json').read_text(encoding='utf-8'))
expected=[a['id'] for a in catalog]
for dataset in (sql,dax):
    if [row['id'] for row in dataset]!=expected:
        raise ValueError('As análises devem corresponder ao catálogo completo e ordenado.')
results=[]
for a,s,d in zip(catalog,sql,dax):
    keys=[t[3:]+'_'+c for t,c in a['rows']+a['cols']]
    def indexed(rows):return {tuple(r.get(k) for k in keys):r for r in rows}
    sr,dr=indexed(s['rows']),indexed(d['rows'])
    errors=[]
    if set(sr)!=set(dr):errors.append('Different groups: '+str(set(sr)^set(dr)))
    maxdiff=0
    for k in set(sr)&set(dr):
        for m in a['measures']:
            x,y=sr[k][m],dr[k][m]
            if x is None or y is None:
                if x!=y:errors.append(str((k,m,x,y)))
            else:
                delta=abs(float(x)-float(y));maxdiff=max(maxdiff,delta)
                if not math.isclose(float(x),float(y),rel_tol=1e-6,abs_tol=1e-6):errors.append(str((k,m,x,y)))
    results.append({'analysis':a['id'],'status':'PASS' if not errors else 'FAIL','sql_rows':len(sr),'dax_rows':len(dr),'max_abs_difference':maxdiff,'errors':errors})
args.output.write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps(results,ensure_ascii=False,indent=2))
assert all(r['status']=='PASS' for r in results)
