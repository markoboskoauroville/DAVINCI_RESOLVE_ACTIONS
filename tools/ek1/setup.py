t=project.GetCurrentTimeline(); o={"en":[t.GetIsTrackEnabled("audio",n) for n in (1,2,3)]}
o["set2"]=t.SetTrackEnable("audio",2,True); o["en2"]=t.GetIsTrackEnabled("audio",2)
o["page"]=resolve.OpenPage(PAGE); t.SetCurrentTimecode("00:00:05:00"); result=o
