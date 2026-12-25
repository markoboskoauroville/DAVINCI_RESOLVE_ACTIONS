import time
T=time.perf_counter; t=project.GetCurrentTimeline(); a=T(); last=None; big=[]; n=0; tcs=[]
while T()-a<9:
    y=T(); tc=t.GetCurrentTimecode(); d=T()-y; n+=1
    if d>.1: big.append((round(y-a,2),round(d,2)))
    if not tcs or tcs[-1][1]!=tc: tcs.append((round(T()-a,2),tc))
    time.sleep(PER)
result={"page":resolve.GetCurrentPage(),"calls":n,"calls_over_100ms":big,"tc_changes":len(tcs),"first":tcs[:3],"last":tcs[-1]}
