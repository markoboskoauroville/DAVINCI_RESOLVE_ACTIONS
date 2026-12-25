import time
T=time.perf_counter
def st(v):
    v=sorted(x*1000 for x in v); return {"n":len(v),"median_ms":round(v[len(v)//2],3),"max_ms":round(v[-1],3),"min_ms":round(v[0],3)}
assert project.GetName()=="TEST_EK1_E16"
t=project.GetCurrentTimeline(); o={}
o["set_tc"]=t.SetCurrentTimecode("00:00:25:00"); o["tc"]=t.GetCurrentTimecode()
o["selected_before"]=len(t.GetSelectedClips() or [])
def frame(tc,fps=25):
    h,m,s,f=[int(x) for x in tc.replace(";",":").split(":")]; return ((h*60+m)*60+s)*fps+f
def under(n,f):
    for c in t.GetItemListInTrack("audio",n) or []:
        if c.GetStart()<=f<c.GetEnd(): return c
f=frame(t.GetCurrentTimecode())
for n in (1,2):
    x=T(); c=under(n,f); d=T()-x
    b=c.GetProperties()["AudioVolume"]; ts=[]; ok=[]; rb=[]
    for k in range(20):
        v=round(-0.1*(k+1)*3-0.03*k,3); x=T(); r=c.SetProperties({"AudioVolume":v}); ts.append(T()-x); ok.append(r); rb.append((v,c.GetProperties()["AudioVolume"]))
    o["track%d"%n]={"clip":[c.GetName(),c.GetStart(),c.GetEnd()],"find_ms":round(d*1000,3),"before":b,"set":st(ts),"all_true":all(ok),"readback":rb[:5],"max_err":max(abs(a-b) for a,b in rb)}
    c.SetProperties({"AudioVolume":0.0})
c=under(1,f); lim=[]
for v in (0.01,0.001,0.1,30,31,-100,-101): lim.append((v,c.SetProperties({"AudioVolume":v}),c.GetProperties()["AudioVolume"]))
c.SetProperties({"AudioVolume":0.0}); o["fine_and_limits"]=lim
o["others_unchanged"]=all(i.GetProperties()["AudioVolume"]==0 for n in range(1,17) for i in t.GetItemListInTrack("audio",n))
o["selected_after"]=len(t.GetSelectedClips() or [])
def rep(fn,n=50):
    v=[]
    for _ in range(n): x=T(); fn(); v.append(T()-x)
    return st(v)
o["read_tc"]=rep(t.GetCurrentTimecode); o["read_end"]=rep(lambda:(t.GetStartFrame(),t.GetEndFrame())); o["read_inout"]=rep(t.GetMarkInOut)
o["props1"]=rep(lambda:c.GetProperties()); o["items1track"]=rep(lambda:t.GetItemListInTrack("audio",1)); o["find1"]=rep(lambda:under(1,f)); o["project_and_timeline"]=rep(lambda:project.GetCurrentTimeline().GetUniqueId())
def full():
    g=frame(t.GetCurrentTimecode()); return [under(n,g).GetProperties()["AudioVolume"] for n in range(1,17)]
o["full16_uncached"]=rep(full,20)
cache={n:[(c.GetStart(),c.GetEnd(),c) for c in t.GetItemListInTrack("audio",n)] for n in range(1,17)}
def fast():
    g=frame(t.GetCurrentTimecode()); return [next(c for a,b,c in cache[n] if a<=g<b).GetProperties()["AudioVolume"] for n in range(1,17)]
o["full16_cached_items"]=rep(fast,50)
o["inout_none"]=t.GetMarkInOut(); o["setinout"]=t.SetMarkInOut(100,349); o["inout"]=t.GetMarkInOut(); o["clear"]=t.ClearMarkInOut(); o["inout_cleared"]=t.GetMarkInOut()
result=o
