#!/usr/bin/env python3
"""Test-only fixed-calendar oracle; NOT medication policy, OS alarm code, or clinical validation."""
import json, re
from datetime import date, timedelta
from pathlib import Path

def generate(c):
    kind=c['kind']; slots=c['slots']
    if kind not in ('daily','weekdays','every_n_days','once'): raise ValueError('unsupported')
    if c['ongoing'] and c['end']: raise ValueError('duration_conflict')
    if not c['end']: raise ValueError('duration_required') # finite vectors only
    a,b=date.fromisoformat(c['start']),date.fromisoformat(c['end'])
    if b<a: raise ValueError('end_before_start')
    if (b-a).days>366: raise ValueError('vector_too_large')
    if kind=='once' and a!=b: raise ValueError('once_date_conflict')
    if kind=='weekdays' and not c['weekdays']: raise ValueError('weekdays_required')
    if kind=='every_n_days' and (not isinstance(c['interval_days'],int) or c['interval_days']<1): raise ValueError('interval_required')
    if len({s['id'] for s in slots})!=len(slots): raise ValueError('duplicate_slot')
    if len({s['time'] for s in slots})!=len(slots): raise ValueError('duplicate_time')
    if any(not re.fullmatch(r'(?:[01][0-9]|2[0-3]):[0-5][0-9]',s['time']) for s in slots): raise ValueError('invalid_time')
    days=['MO','TU','WE','TH','FR','SA','SU']; out=[]
    for i in range((b-a).days+1):
        d=a+timedelta(days=i)
        if kind=='weekdays' and days[d.weekday()] not in c['weekdays']: continue
        if kind=='every_n_days' and i%c['interval_days']!=0: continue
        for s in sorted(slots,key=lambda x:x['time']):out.append(f"{d.isoformat()}T{s['time']}/{s['id']}")
    return out

def main():
    vectors=json.loads(Path(__file__).with_name('schedule_vectors.json').read_text())
    for v in vectors:
        try: actual=generate(v['input'])
        except ValueError as e:
            assert v.get('error')==str(e),(v['id'],str(e)); continue
        assert 'error' not in v and actual==v['expected'],(v['id'],actual)
    print(f'PASS: {len(vectors)} finite calendar reference vectors. No app/OS/clinical tests executed.')
if __name__=='__main__': main()
