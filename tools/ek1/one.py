import time
T=time.perf_counter; t=project.GetCurrentTimeline(); r=[]
a=T()
for _ in range(8):
    y=T(); tc=t.GetCurrentTimecode(); r.append((tc,round((T()-y)*1000,1))); time.sleep(.15)
result={"page":resolve.GetCurrentPage(),"r":r}
