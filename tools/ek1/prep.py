assert project.GetName()=="TEST_EK1_E16"
t=project.GetCurrentTimeline(); mp=project.GetMediaPool(); o={}
if not t.GetItemListInTrack("video",1):
    m=mp.ImportMedia(["/Users/markobosko/Movies/TEST_EK1/test1080.mov"])[0]
    o["v"]=len(mp.AppendToTimeline([{"mediaPoolItem":m,"startFrame":0,"endFrame":2000,"mediaType":1,"trackIndex":1,"recordFrame":0}]) or [])
for n in range(1,17):
    for k,c in enumerate(t.GetItemListInTrack("audio",n)): c.SetProperties({"AudioVolume":(-30.0 if k%2==0 else -36.0) if n<=2 else -100.0})
o["page"]=resolve.OpenPage(args[0] if 'args' in globals() and args else "edit"); t.SetCurrentTimecode("00:00:00:00")
o["tc"]=t.GetCurrentTimecode(); o["sel"]=len(t.GetSelectedClips() or []); o["save"]=pm.SaveProject(); result=o
