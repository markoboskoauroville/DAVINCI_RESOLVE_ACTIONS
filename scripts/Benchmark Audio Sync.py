"""Benchmark Resolve waveform AutoSyncAudio against a known external-audio delay.

Run only through resolve-run. The video item must carry the reference waveform;
the WAV carries the selected microphone's waveform.
"""
import os
import sys
import time


if len(sys.argv) != 3:
    raise RuntimeError("usage: Benchmark Audio Sync.py <camera-video.mov> <selected-audio.wav>")

video_path = os.path.abspath(os.path.expanduser(sys.argv[1]))
audio_path = os.path.abspath(os.path.expanduser(sys.argv[2]))
for path in [video_path, audio_path]:
    if not os.path.isfile(path):
        raise RuntimeError("file does not exist: " + path)

if project is None:
    raise RuntimeError("open a Resolve project before running the benchmark")

pool = project.GetMediaPool()
root = pool.GetRootFolder()
name = "WCR AUTO ALIGN BENCHMARK " + time.strftime("%Y-%m-%d %H-%M-%S")
folder = next((f for f in root.GetSubFolderList() if f.GetName() == name), None) or pool.AddSubFolder(root, name)
if folder is None or not pool.SetCurrentFolder(folder):
    raise RuntimeError("could not create/select benchmark bin")

items = pool.ImportMedia([video_path, audio_path]) or []
if len(items) != 2:
    raise RuntimeError("Resolve imported %d of 2 benchmark files" % len(items))

video = next((i for i in items if str(i.GetClipProperty("Type")).lower().startswith("video")), None)
audio = next((i for i in items if str(i.GetClipProperty("Type")).lower() == "audio"), None)
if video is None or audio is None:
    raise RuntimeError("Resolve did not classify the benchmark video/audio")

before = video.GetClipProperty()
ok = pool.AutoSyncAudio(
    [video, audio],
    {
        "syncMode": resolve.AUDIO_SYNC_WAVEFORM,
        "channelNumber": resolve.AUDIO_SYNC_CHANNEL_AUTOMATIC,
        "retainEmbeddedAudio": True,
        "retainVideoMetadata": True,
    },
)
if not ok:
    raise RuntimeError("Resolve AutoSyncAudio returned false")

after = video.GetClipProperty()
pool.SetSelectedClip(video)
resolve.OpenPage("media")

result = {
    "project": project.GetName(),
    "bin": folder.GetName(),
    "video": video_path,
    "audio": audio_path,
    "audioOffsetBefore": before.get("Audio Offset") if isinstance(before, dict) else None,
    "audioOffsetAfter": after.get("Audio Offset") if isinstance(after, dict) else None,
    "syncedAudio": after.get("Synced Audio") if isinstance(after, dict) else None,
    "fps": after.get("FPS") if isinstance(after, dict) else None,
}
