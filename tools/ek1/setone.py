import time
T=time.perf_counter; t=project.GetCurrentTimeline(); r=[]
def fr(tc): h,m,s,f=[int(x) for x in tc.split(":")]; return ((h*60+m)*60+s)*25+f
c=[(i.GetStart(),i.GetEnd(),i) for i in t.GetItemListInTrack("audio",1)]
f0=fr(t.GetCurrentTimecode()); a=T()
while T()-a<14 and len(r)<20:
    f=fr(t.GetCurrentTimecode()); k=next(i for s,e,i in c if s<=f<e); v=[-30.0,-40.0][len(r)%2]
    e0=time.time(); y=T(); ok=k.SetProperties({"AudioVolume":v}); d=T()-y; y=T(); g=k.GetProperties()["AudioVolume"]; d2=T()-y
    f2=fr(t.GetCurrentTimecode()); r.append((round(e0,3),v,ok,g,round(d*1000),round(d2*1000,1),f,f2)); time.sleep(.3)
result={"page":resolve.GetCurrentPage(),"sets":r,"fps":(fr(t.GetCurrentTimecode())-f0)/(T()-a)}
