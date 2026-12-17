"""Local alpha-silhouette framing, not biometric face recognition."""
import collections,json,statistics,subprocess,sys
W,H=480,270
S=4
def component(frame):
    flags=bytearray(v>=128 for v in frame)
    components=[]
    for start in range(W*H):
        if not flags[start]: continue
        flags[start]=0
        q=collections.deque([start]);points=[]
        while q:
            p=q.popleft();points.append(p);x=p%W
            for n in (p-1 if x else -1,p+1 if x<W-1 else -1,p-W,p+W):
                if 0<=n<W*H and flags[n]:
                    flags[n]=0;q.append(n)
        if len(points)>=60: components.append(points)
    components.sort(key=len,reverse=True)
    if not components or not 1200<=len(components[0])<=W*H*.8:
        raise ValueError("No reliable isolated transparent presenter")
    main=components[0]
    if len(components)>1 and len(components[1])>len(main)*.25:
        raise ValueError("Multiple large foreground subjects")
    rows=[[] for _ in range(H)]
    for p in main: rows[p//W].append(p%W)
    top=next(y for y,row in enumerate(rows) if len(row)>=5)
    head=[x for row in rows[top+4:top+36] for x in row]
    if top<2 or top>H-90 or len(head)<250:
        raise ValueError("Presenter head near edge or not identifiable")
    left,right=min(head)*S,(max(head)+1)*S
    if not 96<=right-left<=400: raise ValueError("Unsupported head scale")
    widths=sorted((max(row)-min(row)+1)*S for row in rows[top:] if len(row)>=5)
    body_width=widths[int(.90*(len(widths)-1))]
    return {"top":top*S,"left":left,"right":right,"center":statistics.median(head)*S,"body_width":body_width}
def calibrate(path,preferred):
    p=subprocess.run(["ffprobe","-v","error","-select_streams","v:0","-show_entries","stream=codec_name,width,height:stream_tags=alpha_mode:format=duration","-of","json",path],check=True,capture_output=True,timeout=25)
    m=json.loads(p.stdout);v=m["streams"][0];dur=float(m["format"]["duration"])
    if (v["codec_name"],v["width"],v["height"],{k.lower():val for k,val in v.get("tags",{}).items()}.get("alpha_mode"))!=("vp9",1920,1080,"1"):
        raise ValueError("Expected 1920x1080 VP9 with transparent alpha")
    samples=[]
    for fraction in (.07,.25,.50,.75,.93):
        t=max(0,min(dur-.06,dur*fraction))
        p=subprocess.run(["ffmpeg","-v","error","-ss",str(t),"-threads","2","-c:v","libvpx-vp9","-i",path,"-vf","alphaextract,scale=480:270:flags=area","-frames:v","1","-an","-f","rawvideo","-pix_fmt","gray","-"],check=True,capture_output=True,timeout=30)
        if len(p.stdout)!=W*H: raise ValueError("Missing alpha sample")
        samples.append(component(p.stdout))
    center=statistics.median(s["center"] for s in samples);top=min(s["top"] for s in samples)
    # Normalize close-up and full-body looks to the same 8:7 output tile.
    # A robust upper-body width avoids sizing to a detached matte artifact.
    width=max(640,min(1216,64*int((statistics.median(s["body_width"] for s in samples)*1.12+63)//64)))
    height=width*7//8
    def safe(x,y,w,h):
        return (w>=640 and w<=1216 and h*8==w*7 and 0<=x<=1920-w and 0<=y<=1080-h and x%2==y%2==0 and all(x+.055*w<=s["left"] and s["right"]<=x+.945*w and .012*h<=s["top"]-y<=.19*h and abs(s["center"]-(x+w/2))<=.15*w for s in samples))
    x,y,w,h=preferred
    if abs(w-width)>64 or not safe(x,y,w,h):
        w,h=width,height
        x=max(0,min(1920-w,round((center-w/2)/2)*2))
        y=max(0,min(1080-h,round((top-h*.075)/2)*2))
    if not safe(x,y,w,h): raise ValueError("Presenter moves outside safe crop bounds")
    return {"method":"alpha-head-silhouette-v1","crop":{"x":x,"y":y,"width":w,"height":h},"samples":samples,"source_width":1920,"source_height":1080}
if __name__=="__main__":
    try: print(json.dumps(calibrate(sys.argv[1],tuple(map(int,sys.argv[2:6])))))
    except (ValueError,subprocess.SubprocessError,KeyError,IndexError,StopIteration) as exc:
        print("Automatic calibration failed: "+str(exc),file=sys.stderr);sys.exit(1)