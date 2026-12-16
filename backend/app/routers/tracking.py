"""Public live-tracking link sent to trusted contacts by SMS/push. Works in any browser,
so contacts don't need the app. The 256-bit token in the URL is the only key."""

from fastapi import APIRouter, HTTPException, status
from fastapi.responses import HTMLResponse, Response
from sqlalchemy import select

from app.deps import DB
from app.models import Alert, AlertAudio, AlertLocation
from app.routers.alerts import expire_if_due

router = APIRouter(tags=["tracking"], include_in_schema=False)


def _find(db, token: str) -> Alert:
    alert = db.scalar(select(Alert).where(Alert.share_token == token))
    if alert is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "This link is not valid")
    expire_if_due(db, alert)
    return alert


@router.get("/t/{token}/data")
def tracking_data(token: str, db: DB):
    alert = _find(db, token)
    data = {
        "name": alert.user.full_name,
        "phone": alert.user.phone,
        "kind": alert.kind,
        "status": alert.status,
        "started_at": alert.started_at,
        "ended_at": alert.ended_at,
        "expires_at": alert.expires_at,
        "location": None,
        "path": [],
        "audio": [],
    }
    # Once she has ended it, stop exposing where she is.
    if alert.status == "active" and alert.last_lat is not None:
        data["location"] = {
            "lat": alert.last_lat, "lng": alert.last_lng,
            "accuracy": alert.last_accuracy, "at": alert.last_location_at,
        }
        pts = db.scalars(
            select(AlertLocation).where(AlertLocation.alert_id == alert.id)
            .order_by(AlertLocation.recorded_at.desc()).limit(60)
        )
        data["path"] = [{"lat": p.lat, "lng": p.lng, "at": p.recorded_at} for p in reversed(list(pts))]
    if alert.status == "active":
        clips = db.execute(
            select(AlertAudio.seq, AlertAudio.recorded_at, AlertAudio.duration_ms)
            .where(AlertAudio.alert_id == alert.id).order_by(AlertAudio.seq.desc())
        )
        data["audio"] = [
            {"seq": c.seq, "at": c.recorded_at, "duration_ms": c.duration_ms, "url": f"/t/{token}/audio/{c.seq}"}
            for c in clips
        ]
    return data


@router.get("/t/{token}/audio/{seq}")
def tracking_audio(token: str, seq: int, db: DB):
    alert = _find(db, token)
    clip = db.scalar(select(AlertAudio).where(AlertAudio.alert_id == alert.id, AlertAudio.seq == seq))
    if alert.status != "active" or clip is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Recording not available")
    return Response(clip.data, media_type=clip.content_type,
                    headers={"Cache-Control": "private, no-store", "Referrer-Policy": "no-referrer"})


@router.get("/t/{token}", response_class=HTMLResponse)
def tracking_page(token: str, db: DB):
    _find(db, token)  # 404 for bad links
    return HTMLResponse(PAGE, headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"})


PAGE = """<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex">
<title>SafeHer live location</title>
<style>
:root{--ink:#1d1418;--muted:#6f6468;--line:#eadfe2;--bg:#fbf8f7;--sos:#c4122f;--safe:#1d7a52;--share:#5b3fd1}
*{box-sizing:border-box}body{margin:0;font:16px/1.45 system-ui,-apple-system,Roboto,sans-serif;color:var(--ink);background:var(--bg)}
header{padding:20px 20px 16px;color:#fff;background:var(--sos)}
header.share{background:var(--share)}header.ended{background:var(--safe)}
.tag{font-size:12px;font-weight:700;letter-spacing:.08em;text-transform:uppercase;opacity:.85}
h1{margin:4px 0 2px;font-size:22px;line-height:1.25}
.sub{font-size:14px;opacity:.9}
main{max-width:640px;margin:0 auto;padding:16px}
.map{width:100%;height:56vh;min-height:300px;border:1px solid var(--line);border-radius:12px;background:#eee;display:block}
.meta{display:flex;gap:16px;margin:12px 2px;font-size:14px;color:var(--muted)}
.meta b{color:var(--ink);font-weight:600}
.actions{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-top:8px}
a.btn{display:flex;align-items:center;justify-content:center;min-height:52px;border-radius:12px;font-weight:600;text-decoration:none}
.primary{background:var(--ink);color:#fff}.secondary{border:1.5px solid var(--ink);color:var(--ink)}
.note{margin-top:16px;padding:14px;border:1px solid var(--line);border-radius:12px;background:#fff;font-size:14px;color:var(--muted)}
#audiobox{margin-top:20px}#audiobox h2{font-size:17px;margin:0 0 2px}.hint{margin:0 0 10px;font-size:13px;color:var(--muted)}
.clip{display:flex;align-items:center;gap:10px;padding:10px 12px;margin-bottom:8px;border:1px solid var(--line);border-radius:12px;background:#fff}
.clip span{font-size:13px;color:var(--muted);min-width:72px}.clip audio{flex:1;width:100%}
.empty{display:flex;align-items:center;justify-content:center;text-align:center;padding:24px;color:var(--muted)}
</style></head>
<body>
<header id="hdr"><div class="tag" id="tag">Loading</div><h1 id="title">&nbsp;</h1><div class="sub" id="sub">&nbsp;</div></header>
<main>
  <div id="mapbox"></div>
  <div class="meta"><span>Updated <b id="upd">-</b></span><span>Accuracy <b id="acc">-</b></span></div>
  <div class="actions">
    <a class="btn primary" id="dir" target="_blank" rel="noopener">Get directions</a>
    <a class="btn secondary" id="call">Call</a>
  </div>
  <section id="audiobox" hidden>
    <h2>Sound from her phone</h2>
    <p class="hint">Recorded around her during this SOS, about a minute per clip, newest first.</p>
    <div id="clips"></div>
  </section>
  <div class="note" id="note">If you think she is in danger, call the police on 100 (Nepal) or your local emergency number.</div>
</main>
<script>
const url = location.pathname.replace(/\\/$/, '') + '/data';
let shown = null;
const $ = id => document.getElementById(id);
function ago(t){ if(!t) return '-'; const s=Math.max(0,(Date.now()-new Date(t))/1000);
  if(s<60) return Math.round(s)+'s ago'; if(s<3600) return Math.round(s/60)+' min ago'; return new Date(t).toLocaleString(); }
function dist(a,b){ const R=6371000,r=Math.PI/180,dl=(b.lat-a.lat)*r,dn=(b.lng-a.lng)*r;
  const h=Math.sin(dl/2)**2+Math.cos(a.lat*r)*Math.cos(b.lat*r)*Math.sin(dn/2)**2; return 2*R*Math.asin(Math.sqrt(h)); }
function setMap(loc){
  const box=$('mapbox');
  if(!loc){ box.innerHTML=''; const d=document.createElement('div'); d.className='map empty';
    d.textContent='Waiting for her location...'; box.appendChild(d); shown=null; return; }
  if(shown && dist(shown,loc)<15) return;  // avoid reloading the map for tiny moves
  shown=loc;
  const f=document.createElement('iframe'); f.className='map'; f.loading='lazy'; f.referrerPolicy='no-referrer';
  f.src='https://maps.google.com/maps?q='+loc.lat+','+loc.lng+'&z=16&output=embed';
  box.replaceChildren(f);
}
function setAudio(clips){
  $('audiobox').hidden = clips.length===0;
  const box=$('clips'), have=new Set([...box.children].map(c=>c.dataset.seq));
  for(const c of clips.slice().reverse()){   // oldest first, each new one goes on top
    if(have.has(String(c.seq))) continue;
    const row=document.createElement('div'); row.className='clip'; row.dataset.seq=c.seq;
    const t=document.createElement('span'); t.textContent=new Date(c.at).toLocaleTimeString([], {hour:'2-digit',minute:'2-digit'});
    const a=document.createElement('audio'); a.controls=true; a.preload='none'; a.src=c.url;
    row.append(t,a); box.prepend(row);
  }
  for(const el of [...box.children]) if(!clips.some(c=>String(c.seq)===el.dataset.seq)) el.remove();
}
async function tick(){
  let d; try{ const r=await fetch(url,{cache:'no-store'}); if(!r.ok) throw 0; d=await r.json(); }catch(e){ return; }
  const first=d.name.split(' ')[0], ended=d.status!=='active';
  $('hdr').className = ended ? 'ended' : d.kind;
  $('tag').textContent = ended ? 'Ended' : (d.kind==='sos' ? 'SOS alert' : 'Live location');
  $('title').textContent = ended ? first+' ended this '+(d.kind==='sos'?'alert':'share')
                                 : (d.kind==='sos' ? first+' needs help' : first+' is sharing her trip');
  $('sub').textContent = 'Started '+new Date(d.started_at).toLocaleString();
  $('call').href='tel:'+d.phone; $('call').textContent='Call '+first;
  if(ended){ setAudio([]); setMap(null); $('mapbox').firstChild.textContent='Location is no longer shared.';
    $('upd').textContent=ago(d.ended_at); $('acc').textContent='-'; $('dir').style.display='none'; return; }
  setAudio(d.audio||[]);
  setMap(d.location);
  if(d.location){ $('upd').textContent=ago(d.location.at);
    $('acc').textContent=d.location.accuracy!=null ? '±'+Math.round(d.location.accuracy)+' m' : '-';
    $('dir').href='https://www.google.com/maps/dir/?api=1&destination='+d.location.lat+','+d.location.lng; }
  setTimeout(tick, 10000);
}
tick();
</script>
</body></html>"""
