p=pm.CreateProject("TEST_EK1_E16")
o={"created":bool(p)}
if p:
    p.SetSetting("timelineFrameRate","25")
    mp=p.GetMediaPool()
    a=mp.ImportMedia(["/Users/markobosko/Movies/TEST_EK1/tone1k.wav","/Users/markobosko/Movies/TEST_EK1/tone440.wav"])
    c={x.GetName():x for x in a}
    t=mp.CreateEmptyTimeline("EK1"); p.SetCurrentTimeline(t)
    while t.GetTrackCount("audio")<16: 
        if not t.AddTrack("audio","stereo"): break
    s=t.GetStartFrame()
    infos=[]
    for n in range(1,17):
        m=c["tone1k.wav" if n!=2 else "tone440.wav"]
        for k in range(4):
            infos.append({"mediaPoolItem":m,"startFrame":k*500,"endFrame":(k+1)*500,"mediaType":2,"trackIndex":n,"recordFrame":s+k*500})
    r=mp.AppendToTimeline(infos)
    o.update(tracks=t.GetTrackCount("audio"),sub=[t.GetTrackSubType("audio",n) for n in range(1,17)],placed=len([x for x in r if x]),start=s,end=t.GetEndFrame(),tc=t.GetCurrentTimecode(),save=pm.SaveProject(),
      items=[[(i.GetStart(),i.GetEnd()) for i in t.GetItemListInTrack("audio",n)] for n in (1,2,16)],props=t.GetItemListInTrack("audio",1)[0].GetProperties())
result=o
