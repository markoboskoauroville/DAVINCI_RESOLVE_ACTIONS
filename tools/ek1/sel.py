t=project.GetCurrentTimeline()
result={"tc":t.GetCurrentTimecode(),"sel":[(i.GetTrackTypeAndIndex(),i.GetStart(),i.GetProperties().get("AudioVolume")) for i in (t.GetSelectedClips() or [])]}
