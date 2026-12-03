#!/usr/bin/env python3
"""Build a review or demo video from a storyboard (review-demo-video skill).

    python3 build_video.py storyboard.json

One clip per scene, each with a caption bar naming the step. Pop-up windows
are shown over a dimmed still of the page that opened them. The agent's
browser overlay is removed: the orange glow is cropped off, the "Claude is
working here" badge is filled in with delogo, and the crop follows Chrome's
"started debugging" bar, which comes and goes and pushes the page down. Every
scene is paced on its own (stills capped at a reading hold), then the cards
and scenes are joined in storyboard order and a contact sheet is written for
the frame-by-frame review.

Needs ffmpeg/ffprobe and Google Chrome (to render cards and captions).
See storyboard.example.json for every field.
"""
import glob, html, json, os, re, subprocess, sys

CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
W, H, CAP = 1920, 1080, 150
BOX = H - CAP
ENC = ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-an', '-r', '30', '-pix_fmt', 'yuv420p']


def run(args):
    r = subprocess.run(args, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    if r.returncode:
        sys.exit('failed: ' + ' '.join(args[:6]) + '\n' + r.stderr[-1500:])


def duration(path):
    return float(subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', path],
                                capture_output=True, text=True).stdout)


class Build:
    def __init__(self, sb, here):
        self.sb, self.here = sb, here
        self.raw = os.path.join(here, sb.get('raw', 'raw'))
        self.work = os.path.join(here, sb.get('work', 'work'))
        os.makedirs(self.work, exist_ok=True)
        st = sb.get('style', {})
        self.green = st.get('background', '0x1F4D3A')
        self.band = st.get('caption_background', '#163829')
        self.accent = st.get('accent', '#DCC4F0')
        self.font = st.get('font', 'Commissioner')
        self.wordmark = st.get('wordmark')  # path to a white SVG/PNG logo for cards
        # Geometry of the agent's Chrome window at 2x (a 1200x841 window).
        ov = sb.get('overlay', {})
        self.top_h = ov.get('address_bar_px', 92)      # address bar kept above the page
        self.left = ov.get('page_left_px', 150)        # crops the tab strip and the left glow
        self.width = ov.get('page_width_px', 2230)
        self.page_y = ov.get('page_top_px', 112)       # page top without the debugging bar
        self.bar_h = ov.get('debug_bar_px', 112)       # how far the bar pushes the page down
        self.page_h = ov.get('page_height_px', 1448)
        self.badge = ov.get('badge_box', [1022, 93, 572, 100])  # x, y, w, h of the badge, no bar
        self.bar_pixel = ov.get('debug_bar_probe', [1700, 150, '373536'])

    # -- the overlay -------------------------------------------------------
    def bar_expr(self, src):
        """Time expression that is 1 while Chrome's debugging bar shows."""
        path = os.path.join(self.work, src + '.bar')
        x, y, gray = self.bar_pixel
        if not os.path.exists(path):
            out = subprocess.run(['ffmpeg', '-loglevel', 'error', '-i', os.path.join(self.raw, src + '.mp4'), '-vf',
                                  f'fps=4,crop=2:2:{x}:{y},scale=1:1,format=rgb24', '-f', 'rawvideo', '-'],
                                 capture_output=True).stdout
            open(path, 'w').write(' '.join(out[i:i + 3].hex() for i in range(0, len(out), 3)))
        v = [p == gray for p in open(path).read().split()]
        spans, s = [], None
        for i, b in enumerate(v + [False]):
            if b and s is None:
                s = i
            if not b and s is not None:
                spans.append((max(0, s / 4 - 0.25), i / 4)); s = None
        return spans

    def page(self, spans, shift=0.0, const=None):
        def ex(sp):
            return '+'.join(f'between(t\\,{a - shift:.2f}\\,{b - shift:.2f})' for a, b in sp) or '0'
        e = ex(spans) if const is None else ('1' if const else '0')
        bx, by, bw, bh = self.badge
        return (f"delogo=x={bx}:y={by}:w={bw}:h={bh}:enable='not({e})',"
                f"delogo=x={bx}:y={by + self.bar_h}:w={bw}:h={bh}:enable='{e}',"
                f"split[s][c];[s]crop={self.width}:{self.top_h}:{self.left}:0[top];"
                f"[c]crop=w={self.width}:h={self.page_h}:x={self.left}:y='{self.page_y}+{self.bar_h}*({e})'[mid];"
                f"[top][mid]vstack")

    # -- text --------------------------------------------------------------
    def render(self, name, body_html, w, h, css):
        page = (f'<!doctype html><meta charset="utf-8"><link href="https://fonts.googleapis.com/css2?family='
                f'{self.font}:wght@300..700&display=swap" rel="stylesheet"><style>html,body{{margin:0;width:{w}px;'
                f'height:{h}px;color:#fff;font-family:{self.font},system-ui,sans-serif}}{css}</style>{body_html}')
        f = os.path.join(self.work, name + '.html')
        open(f, 'w').write(page)
        run([CHROME, '--headless=new', '--disable-gpu', '--hide-scrollbars', f'--window-size={w},{h}',
             '--virtual-time-budget=4000', f'--screenshot={os.path.join(self.work, name + ".png")}', 'file://' + f])
        return os.path.join(self.work, name + '.png')

    def caption(self, name, kicker, text):
        css = (f'body{{background:{self.band}}}main{{box-sizing:border-box;height:{CAP}px;padding:22px 80px;display:flex;'
               f'flex-direction:column;justify-content:center}}.k{{color:{self.accent};font-size:24px;font-weight:600;'
               f'margin:0 0 8px}}p{{font-size:34px;line-height:1.3;margin:0}}')
        return self.render(name + '-cap', f'<main><div class="k">{html.escape(kicker)}</div><p>{text}</p></main>', W, CAP, css)

    def card(self, name, c):
        logo = f'<img src="file://{os.path.abspath(self.wordmark)}" alt="">' if self.wordmark else ''
        body = ''.join(f'<p>{html.escape(p)}</p>' for p in c.get('body', []))
        items = ''.join(f'<li>{html.escape(p)}</li>' for p in c.get('list', []))
        doc = (f'<main>{logo}<p class="k">{html.escape(c.get("kicker", ""))}</p><h1>{html.escape(c["title"])}</h1>'
               f'{body}<ul>{items}</ul></main>')
        for code in c.get('code', []):
            doc = doc.replace(code, f'<code>{code}</code>')
        css = (f'body{{background:#{self.green[2:]}}}main{{box-sizing:border-box;height:{H}px;padding:120px 160px;'
               f'display:flex;flex-direction:column;justify-content:center}}img{{height:56px;width:auto;'
               f'align-self:flex-start;margin-bottom:64px}}.k{{color:{self.accent};font-size:30px;font-weight:500;'
               f'margin:0 0 20px}}h1{{font-size:72px;font-weight:600;line-height:1.1;margin:0 0 40px;max-width:1500px}}'
               f'p,li{{font-size:38px;line-height:1.45;color:#E8EDEA;max-width:1500px;margin:0 0 22px}}'
               f'ul{{margin:0;padding-left:1.1em}}code{{font-family:ui-monospace,Menlo,monospace;font-size:.92em}}')
        png = self.render(name, doc, W, H, css)
        out = os.path.join(self.work, name + '.mp4')
        run(['ffmpeg', '-y', '-loop', '1', '-t', str(c.get('seconds', 7)), '-i', png, '-vf',
             f'scale={W}:{H},format=yuv420p', *ENC, out])
        return out

    # -- scenes ------------------------------------------------------------
    def fit(self):
        return f"scale=-2:{BOX},pad={W}:{BOX}:(ow-iw)/2:0:color={self.green}"

    def main_scene(self, s, cap):
        src = s['source']
        rng = s['ranges']
        a, b = min(r[0] for r in rng), max(r[1] for r in rng)
        sel = '+'.join(f'between(t,{x - a:.3f},{y - a:.3f})' for x, y in rng)
        out = os.path.join(self.work, s['name'] + '-raw.mp4')
        run(['ffmpeg', '-y', '-ss', str(a), '-to', str(b), '-i', os.path.join(self.raw, src + '.mp4'), '-i', cap,
             '-filter_complex', f"[0:v]setpts=PTS-STARTPTS,{self.page(self.bar_expr(src), shift=a)},select='{sel}',"
             f"setpts=N/FRAME_RATE/TB,{self.fit()}[v];[v][1:v]vstack", *ENC, out])
        return out

    def pop_scene(self, s, cap):
        bg = s['background']
        still = os.path.join(self.work, s['name'] + '-bg.png')
        spans = self.bar_expr(bg['source'])
        on = any(x <= bg['t'] <= y for x, y in spans)
        run(['ffmpeg', '-y', '-ss', str(bg['t']), '-i', os.path.join(self.raw, bg['source'] + '.mp4'), '-frames:v', '1',
             '-filter_complex', self.page(spans, const=on) + f",scale=-2:{BOX},eq=brightness=-0.28:saturation=0.6", still])
        lo, hi = s['frames']
        min_bytes = s.get('min_bytes', 50000)  # drops blank or loading frames
        frames = [p for p in sorted(glob.glob(os.path.join(self.raw, s['source'], '*.png')))
                  if lo <= int(os.path.basename(p)[:5]) <= hi and os.path.getsize(p) > min_bytes]
        if not frames:
            sys.exit(f"{s['name']}: no frames between {lo} and {hi}")
        lst = os.path.join(self.work, s['name'] + '-frames.txt')
        rate = s.get('rate', 2.5)
        with open(lst, 'w') as o:
            for p in frames:
                o.write(f"file '{os.path.abspath(p)}'\nduration {1 / rate:.4f}\n")
        out = os.path.join(self.work, s['name'] + '-raw.mp4')
        run(['ffmpeg', '-y', '-loop', '1', '-i', still, '-f', 'concat', '-safe', '0', '-i', lst, '-i', cap,
             '-filter_complex', f"[0:v]pad={W}:{BOX}:(ow-iw)/2:0:color={self.green}[bg];[1:v]scale=-2:{s.get('height', 880)},"
             f"format=rgba[p];[bg][p]overlay=(W-w)/2:(H-h)/2:shortest=1,format=yuv420p[v];[v][2:v]vstack", *ENC, out])
        return out

    def pace(self, name, src, hold, minimum):
        crop = f'crop={W * 8 // 10}:{int(BOX * 0.8)}:{W // 10}:{int(BOX * 0.1)}'  # ignores the pulsing edge glow
        log = subprocess.run(['ffmpeg', '-hide_banner', '-i', src, '-vf', f'{crop},freezedetect=n=0.003:d=1.5', '-map', '0:v',
                              '-f', 'null', '-'], capture_output=True, text=True).stderr
        dur = duration(src)
        st = [float(x) for x in re.findall(r'freeze_start: ([0-9.]+)', log)]
        en = [float(x) for x in re.findall(r'freeze_end: ([0-9.]+)', log)]
        en += [dur] * (len(st) - len(en))
        cut = [(a + hold, b) for a, b in zip(st, en) if b - a > hold + 0.3]
        ex = '+'.join(f'between(t,{a:.3f},{b:.3f})' for a, b in cut) or '0'
        tmp = os.path.join(self.work, name + '-tmp.mp4')
        run(['ffmpeg', '-y', '-i', src, '-vf', f"select='not({ex})',setpts=N/FRAME_RATE/TB,"
             f"tpad=stop_mode=clone:stop_duration={minimum}", *ENC, tmp])
        keep = max(minimum, duration(tmp) - minimum)
        out = os.path.join(self.work, name + '.mp4')
        run(['ffmpeg', '-y', '-i', tmp, '-t', f'{keep:.3f}', *ENC, out])
        print(f'{name}: {dur:.1f}s -> {keep:.1f}s')
        return out

    def go(self):
        clips = []
        for i, item in enumerate(self.sb['sequence'], 1):
            if 'card' in item:
                clips.append(self.card(f'card{i:02d}', item['card']))
                continue
            s = item['scene']
            cap = self.caption(s['name'], s.get('kicker', ''), s['caption'])
            raw = self.main_scene(s, cap) if s['kind'] == 'main' else self.pop_scene(s, cap)
            clips.append(self.pace(s['name'], raw, s.get('hold', 3), s.get('minimum', 4.5)))
        lst = os.path.join(self.work, 'list.txt')
        open(lst, 'w').write(''.join(f"file '{os.path.abspath(c)}'\n" for c in clips))
        out = os.path.join(self.here, self.sb.get('out', 'demo.mp4'))
        run(['ffmpeg', '-y', '-f', 'concat', '-safe', '0', '-i', lst, *ENC, out])
        sheet = out[:-4] + '-review.png'
        run(['ffmpeg', '-y', '-i', out, '-vf', 'fps=1,scale=320:-1,tile=10x14', '-frames:v', '1', sheet])
        print(f'wrote {out} ({duration(out):.1f}s) and the 1 fps review sheet {sheet}')


if __name__ == '__main__':
    path = sys.argv[1] if len(sys.argv) > 1 else 'storyboard.json'
    Build(json.load(open(path)), os.path.dirname(os.path.abspath(path))).go()
