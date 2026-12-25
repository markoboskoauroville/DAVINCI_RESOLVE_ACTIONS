import time
assert project.GetName()=="TEST_EK1_E16"
T=time.perf_counter; t=project.GetCurrentTimeline(); o={}
def fr(tc): h,m,s,f=[int(x) for x in tc.split(":")]; return ((h*60+m)*60+s)*25+f
def st(v):
    v=sorted(x*1000 for x in v); return {"n":len(v),"median_ms":round(v[len(v)//2],2),"p95_ms":round(v[int(len(v)*.95)],2),"max_ms":round(v[-1],2)}
cache={n:[(c.GetStart(),c.GetEnd(),c) for c in t.GetItemListInTrack("audio",n)] for n in range(1,17)}
def cur(n,f): return next((c for a,b,c in cache[n] if a<=f<b),None)
def under(n,f):
    for c in t.GetItemListInTrack("audio",n):
        if c.GetStart()<=f<c.GetEnd(): return c
now=lambda: fr(t.GetCurrentTimecode())
o["started"]=True
def phase(name,secs,work,period=0):
    a=T(); fa=now(); last=fa; lt=a; gap=0; jumps=0; seen=1; w=[]; n=0
    while T()-a<secs:
        y=T(); work(); w.append(T()-y); n+=1
        f=now()
        if f!=last:
            gap=max(gap,T()-lt); jumps=max(jumps,f-last); seen+=1; last=f; lt=T()
        d=period-(T()-y)
        if d>0: time.sleep(d)
    o[name]={"playhead_fps":round((now()-fa)/(T()-a),2),"loops_per_s":round(n/(T()-a),1),"largest_jump_frames":jumps,"longest_still_ms":round(gap*1000),"work":st(w)}
if o["started"]:
    phase("A_baseline_tc_only_100Hz",3,lambda:None,.01)
    log=[]
    for n in (1,2):
        ts=[];ok=[]
        for k in range(20):
            c=cur(n,now()); y=T(); r=c.SetProperties({"AudioVolume":-30.0-(k%10)*.5}); ts.append(T()-y); ok.append(r and c.GetProperties()["AudioVolume"]==-30.0-(k%10)*.5); time.sleep(.05)
        o["B_set20_track%d"%n]=dict(st(ts),all_ok=all(ok))
    find=[]
    for k in range(30):
        f=now(); y=T(); under(1+k%16,f); find.append(T()-y)
    o["find_clip_playing"]=st(find)
    def full():
        f=now(); [cur(n,f).GetProperties()["AudioVolume"] for n in range(1,17)]; t.GetMarkInOut(); t.GetEndFrame()
    phase("C_full_display_10Hz",4,full,.1); phase("C_full_display_25Hz",4,full,.04); phase("C_full_display_50Hz",4,full,.02); phase("C_full_display_flat_out",4,full,0)
    def both(k=[0]):
        k[0]+=1; full(); cur(1,now()).SetProperties({"AudioVolume":-40.0-(k[0]%20)*.1})
    phase("D_25Hz_display_plus_a_set_each",4,both,.04)
    phase("D_flat_out_display_plus_set",4,both,0)
    phase("E_baseline_again",3,lambda:None,.01)
    o["sel_after"]=len(t.GetSelectedClips() or [])
result=o
