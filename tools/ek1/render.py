import time
# offline proof: levels by clip on track 1 only (1 kHz tone, -20 dBFS peak); clip k gets a level
assert project.GetName()=="TEST_EK1_E16"
t=project.GetCurrentTimeline(); lv=[0.0,-6.0,-12.34,6.0]
for n in range(2,17): t.SetTrackEnable("audio",n,False)
for c,v in zip(t.GetItemListInTrack("audio",1),lv): c.SetProperties({"AudioVolume":v})
o={}
o["formats"]=project.GetRenderFormats()
o["wavcodecs"]=project.GetRenderCodecs("wav")
o["preset"]=project.LoadRenderPreset("Audio Only"); o["cur"]=project.GetCurrentRenderFormatAndCodec()
o["set"]=project.SetRenderSettings({"SelectAllFrames":True,"TargetDir":"/Users/markobosko/Movies/TEST_EK1","CustomName":"render_levels","ExportVideo":False,"ExportAudio":True,"AudioCodec":"lpcm","AudioBitDepth":24,"AudioSampleRate":48000})
j=project.AddRenderJob(); o["job"]=j
o["start"]=project.StartRendering([j]) if j else None
x=time.time()
while project.IsRenderingInProgress() and time.time()-x<60: time.sleep(.2)
o["status"]=project.GetRenderJobStatus(j) if j else None
if j: project.DeleteRenderJob(j)
for n in range(2,17): t.SetTrackEnable("audio",n,True)
for n in range(1,17):
    for c in t.GetItemListInTrack("audio",n): c.SetProperties({"AudioVolume":-60.0})
o["save"]=pm.SaveProject(); o["page"]=resolve.GetCurrentPage()
result=o
