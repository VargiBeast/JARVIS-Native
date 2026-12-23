"""Audit all presentation timestamps, including the dissolve, with ffprobe."""
from pathlib import Path
import json
import subprocess

root = Path(__file__).resolve().parent
for name, size in [('Aurora-3840x2160-120.mp4', (3840,2160)),
                   ('Aurora-1080x1920-120.mp4',(1080,1920)),
                   ('Aurora-2520x1080-120.mp4',(2520,1080)),
                   ('../Sources/JARVIS/Resources/Aurora.mp4',(3840,2160))]:
    data = json.loads(subprocess.check_output([
        'ffprobe','-v','error','-show_streams','-show_packets',
        '-show_entries','packet=stream_index,pts_time','-of','json',str(root / name)]))
    video, audio = data['streams']
    assert (video['width'], video['height']) == size
    assert video['avg_frame_rate'] == '120/1'
    assert audio['channels'] == 2
    assert abs(float(audio['duration'])-float(video['duration'])) < .01
    pts = sorted(float(p['pts_time']) for p in data['packets'] if p['stream_index']==video['index'])
    assert len(pts) == 1778
    assert max(abs(t - i/120) for i,t in enumerate(pts)) < .000001
    print(name, '1778 consecutive frames, 120 Hz, stereo')
