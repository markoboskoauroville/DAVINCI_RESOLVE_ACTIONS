import time
T=time.perf_counter; t=project.GetCurrentTimeline(); o={}
def fr(tc): h,m,s,f=[int(x) for x in tc.split(":")]; return ((h*60+m)*60+s)*25+f
c=[(i.GetStart(),i.GetEnd(),i) for i in t.GetItemListInTrack("audio",1)]
def one(v):
    f=fr(t.GetCurrentTimecode()); k=next((i for s,e,i in c if s<=f<e),None)
    if not k: return None
    y=T(); k.SetProperties({"AudioVolume":v}); return round((T()-y)*1000)
for per in (.2,.1,.05,.02):
    a=T(); fa=fr(t.GetCurrentTimecode()); r=[]
    while T()-a<3: 
        r.append(one(-30-(len(r)%20)*.5)); time.sleep(per)
    o[str(per)]={"n":len(r),"set_ms":sorted(r,key=lambda z:z or 0)[-6:],"median":sorted(z or 0 for z in r)[len(r)//2],"fps":round((fr(t.GetCurrentTimecode())-fa)/(T()-a),1)}
result=o
