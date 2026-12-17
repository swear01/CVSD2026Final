# O3: + w160 golden (exp/o2/w160/ta6 + rtl307 strict.tsv candidate)
"""Verify harvested points against a single APR netlist and SDF."""
import csv,json,sys
from pathlib import Path

def hashes(p):
    return {name:value for value,name in map(str.split,p.read_text().splitlines())}

def summarize(out,design,phase):
    expected=hashes(out/'inputs.sha256')
    assert set(expected)=={'SCE_pr.v','SCE_pr.sdf'}
    gold={'v20':{0:18464,2:42894,5:48261,7:51168},'w160':{0:18464,2:42894,5:46338,7:50789},'a14c':{0:18464,2:42894,5:47132,7:50789}}[design]
    def row(ps,pat):
        d=out/f'p{ps}'/f'pat{pat}'
        assert expected.items()<=hashes(d/'inputs.sha256').items(),d
        m=json.loads((d/'summary.json').read_text())
        assert (m['design'],m['period_ps'],m['tb_cycle10_ps'],m['pat'],m['golden'])==(design,ps,16*ps,pat,gold[pat]),d
        assert m['proxy']==('Ap0lr_32' if pat==7 else None)
        assert int((d/'rc').read_text())==int(not m['pass'])
        return [ps,pat,'PASS' if m['pass'] else 'FAIL',m['functional'],m['cycles'],m['tchk'],m['after10'],m['after_tb_cycle10'],m['known_ck'],m['known_reads'],m['first_endpoint'],m['proxy'],expected['SCE_pr.sdf']]
    rows=[row(ps,0) for ps in (1580,1600,1620,1640,1660)]
    lowest=next((r[0] for r in rows if r[2]=='PASS'),None)
    if phase=='all' and lowest:
        rows.extend(row(lowest,pat) for pat in (2,5,7))
    filename='pat0.tsv' if phase=='pat0' else 'results.tsv'
    with (out/filename).open('w') as fp:
        writer=csv.writer(fp,delimiter='\t',lineterminator='\n')
        writer.writerow('period_ps pat gate functional cycles tchk after10 after_tb_cycle10 known_ck known_reads first_endpoint proxy sdf_sha256'.split())
        writer.writerows(rows)
    (out/'lowest_ps').write_text(str(lowest or 'NONE')+'\n')
    if phase=='all':
        verdict='NO_PAT0_PASS' if not lowest else 'PASS' if all(r[2]=='PASS' for r in rows[5:]) else 'FOLLOWUP_FAIL'
        (out/'verdict').write_text(verdict+'\n')
    print(filename,'lowest PAT0 pass',lowest)

if __name__=='__main__':
    summarize(Path(sys.argv[1]),sys.argv[2],sys.argv[3])
