import hashlib,json
tl=project.GetCurrentTimeline()
o={"ver":resolve.GetVersionString(),"page":resolve.GetCurrentPage(),"project":project.GetName(),"db":pm.GetCurrentDatabase(),"folder":pm.GetCurrentFolder(),"n":project.GetTimelineCount(),"rendering":project.IsRenderingInProgress(),"jobs":len(project.GetRenderJobList() or [])}
if tl:
    o.update(tl=tl.GetName(),tc=tl.GetCurrentTimecode(),inout=tl.GetMarkInOut(),start=tl.GetStartFrame(),end=tl.GetEndFrame())
fp=[]
for i in range(1,project.GetTimelineCount()+1):
    t=project.GetTimelineByIndex(i); r=[t.GetName()]
    for k in ("video","audio"):
        for n in range(1,t.GetTrackCount(k)+1):
            r.append([k,n,[(c.GetName(),c.GetStart(),c.GetEnd()) for c in (t.GetItemListInTrack(k,n) or [])]])
    fp.append(r)
o["fingerprint"]=hashlib.sha256(json.dumps(fp).encode()).hexdigest()[:16]
o["projects"]=pm.GetProjectListInCurrentFolder()
result=o
