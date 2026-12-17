// Network first (so a new version shows at once), cache as fallback (so it works offline on the water).
const C='palades-v11',F=['./','index.html','manifest.json','icon-192.png','icon-512.png','fish.png','cpvb.png'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(F.map(u=>new Request(u,{cache:'reload'})))).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const r=e.request;if(r.method!=='GET')return;
  if(r.url.includes('/inscripcions/')||r.url.includes('supabase.co'))return;   // l'app d'inscripcions va sempre per xarxa
  const keep=r.url.startsWith(self.location.origin)||r.url.includes('fonts.g');
  e.respondWith(fetch(r,{cache:'no-cache'}).then(res=>{
    if(res.ok&&keep){const cp=res.clone();caches.open(C).then(c=>c.put(r,cp))}
    return res;
  }).catch(()=>caches.match(r,{ignoreSearch:true}).then(x=>x||(r.mode==='navigate'?caches.match('index.html'):undefined))));
});
